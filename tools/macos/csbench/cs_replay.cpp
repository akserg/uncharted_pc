// Replays one captured compute dispatch (gpu/shim/bbport_cs_capture.h, BB_CS_CAPTURE) with a given
// SPIR-V module, so two shader variants can be compared number by number (compare.py).
//   cs-replay <capture dir> <shader.spv> <out dir> [-n <dispatches>] [-z] [-s]
// -n: dispatch that many times in a row, each reading what the one before wrote, and write the
//     regions after every one (<out>/region<k>.<i>); default 1
// -z: zero everything in the regions that no binding covers (reads past a range give 0, as on GCN)
// -s: also print the driver's device name
// The MoltenVK settings come from the environment (MVK_CONFIG_*), as in the game.
#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>
#include <vulkan/vulkan.h>

#define CHECK(x)                                                                                   \
    do {                                                                                           \
        const VkResult r_ = (x);                                                                   \
        if (r_ != VK_SUCCESS) {                                                                    \
            std::fprintf(stderr, "%s: VkResult %d (line %d)\n", #x, int(r_), __LINE__);            \
            std::exit(1);                                                                          \
        }                                                                                          \
    } while (0)

static std::vector<char> ReadFile(const std::string& path) {
    std::ifstream f(path, std::ios::binary);
    if (!f) {
        std::fprintf(stderr, "cannot read %s\n", path.c_str());
        std::exit(1);
    }
    return {std::istreambuf_iterator<char>(f), {}};
}

struct Binding {
    uint32_t binding, region;
    uint64_t offset, range, guest;
    int written;
};

struct Region {
    uint64_t size;
    VkBuffer buffer;
    VkDeviceMemory memory;
    uint8_t* data;
};

int main(int argc, char** argv) {
    if (argc < 4) {
        std::fprintf(stderr, "usage: cs-replay <capture> <spv> <out> [-n N] [-z] [-s]\n");
        return 2;
    }
    const std::string in = argv[1], spv = argv[2], out = argv[3];
    int iterations = 1;
    bool zero_margin = false, show = false;
    for (int i = 4; i < argc; ++i) {
        if (!std::strcmp(argv[i], "-n") && i + 1 < argc) {
            iterations = std::atoi(argv[++i]);
        } else if (!std::strcmp(argv[i], "-z")) {
            zero_margin = true;
        } else if (!std::strcmp(argv[i], "-s")) {
            show = true;
        }
    }

    uint32_t dims[3]{1, 1, 1};
    std::vector<Region> regions;
    std::vector<Binding> bindings;
    {
        std::ifstream manifest(in + "/manifest.txt");
        std::string line;
        while (std::getline(manifest, line)) {
            std::istringstream s(line);
            std::string key;
            s >> key;
            if (key == "dims") {
                s >> dims[0] >> dims[1] >> dims[2];
            } else if (key == "region") {
                uint32_t index;
                Region region{};
                s >> index >> region.size;
                regions.push_back(region);
            } else if (key == "binding") {
                Binding b{};
                s >> b.binding >> b.region >> b.offset >> b.range >> std::hex >> b.guest >> std::dec >>
                    b.written;
                bindings.push_back(b);
            }
        }
    }
    const std::vector<char> push = ReadFile(in + "/push.bin");
    const std::vector<char> code = ReadFile(spv);

    const VkApplicationInfo app{VK_STRUCTURE_TYPE_APPLICATION_INFO, nullptr, "cs-replay", 1,
                                "cs-replay", 1, VK_API_VERSION_1_3};
    const char* instance_extensions[] = {"VK_KHR_portability_enumeration"};
    const VkInstanceCreateInfo instance_ci{
        VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO, nullptr,
        VK_INSTANCE_CREATE_ENUMERATE_PORTABILITY_BIT_KHR, &app, 0, nullptr, 1, instance_extensions};
    VkInstance instance;
    CHECK(vkCreateInstance(&instance_ci, nullptr, &instance));
    uint32_t count = 1;
    VkPhysicalDevice physical;
    const VkResult enumerated = vkEnumeratePhysicalDevices(instance, &count, &physical);
    if (enumerated != VK_SUCCESS && enumerated != VK_INCOMPLETE) {
        CHECK(enumerated);
    }

    VkPhysicalDeviceVulkan13Features f13{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_3_FEATURES};
    VkPhysicalDeviceVulkan12Features f12{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_2_FEATURES, &f13};
    VkPhysicalDeviceVulkan11Features f11{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_VULKAN_1_1_FEATURES, &f12};
    VkPhysicalDeviceFeatures2 features{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2, &f11};
    vkGetPhysicalDeviceFeatures2(physical, &features);
    features.features.robustBufferAccess = VK_FALSE;

    uint32_t n_ext = 0;
    vkEnumerateDeviceExtensionProperties(physical, nullptr, &n_ext, nullptr);
    std::vector<VkExtensionProperties> ext(n_ext);
    vkEnumerateDeviceExtensionProperties(physical, nullptr, &n_ext, ext.data());
    std::vector<const char*> device_extensions;
    for (const char* wanted : {"VK_KHR_portability_subset", "VK_KHR_workgroup_memory_explicit_layout",
                               "VK_KHR_shader_float_controls2"}) {
        if (std::any_of(ext.begin(), ext.end(), [&](const auto& e) {
                return !std::strcmp(e.extensionName, wanted);
            })) {
            device_extensions.push_back(wanted);
        }
    }
    VkPhysicalDeviceWorkgroupMemoryExplicitLayoutFeaturesKHR explicit_layout{
        VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_WORKGROUP_MEMORY_EXPLICIT_LAYOUT_FEATURES_KHR};
    VkPhysicalDeviceFeatures2 query{VK_STRUCTURE_TYPE_PHYSICAL_DEVICE_FEATURES_2, &explicit_layout};
    vkGetPhysicalDeviceFeatures2(physical, &query);
    explicit_layout.pNext = nullptr;
    f13.pNext = &explicit_layout;

    const float priority = 1.0f;
    const VkDeviceQueueCreateInfo queue_ci{VK_STRUCTURE_TYPE_DEVICE_QUEUE_CREATE_INFO, nullptr, 0, 0,
                                           1, &priority};
    const VkDeviceCreateInfo device_ci{VK_STRUCTURE_TYPE_DEVICE_CREATE_INFO,
                                       &features,
                                       0,
                                       1,
                                       &queue_ci,
                                       0,
                                       nullptr,
                                       uint32_t(device_extensions.size()),
                                       device_extensions.data(),
                                       nullptr};
    VkDevice device;
    CHECK(vkCreateDevice(physical, &device_ci, nullptr, &device));
    VkQueue queue;
    vkGetDeviceQueue(device, 0, 0, &queue);
    VkPhysicalDeviceMemoryProperties memory;
    vkGetPhysicalDeviceMemoryProperties(physical, &memory);
    if (show) {
        VkPhysicalDeviceProperties props;
        vkGetPhysicalDeviceProperties(physical, &props);
        std::printf("device %s\n", props.deviceName);
    }

    for (size_t i = 0; i < regions.size(); ++i) {
        Region& r = regions[i];
        const VkBufferCreateInfo ci{VK_STRUCTURE_TYPE_BUFFER_CREATE_INFO, nullptr, 0, r.size,
                                    VK_BUFFER_USAGE_STORAGE_BUFFER_BIT};
        CHECK(vkCreateBuffer(device, &ci, nullptr, &r.buffer));
        VkMemoryRequirements req;
        vkGetBufferMemoryRequirements(device, r.buffer, &req);
        uint32_t type = 0;
        constexpr VkMemoryPropertyFlags want =
            VK_MEMORY_PROPERTY_HOST_VISIBLE_BIT | VK_MEMORY_PROPERTY_HOST_COHERENT_BIT;
        while (!(req.memoryTypeBits & (1u << type)) ||
               (memory.memoryTypes[type].propertyFlags & want) != want) {
            ++type;
        }
        const VkMemoryAllocateInfo ai{VK_STRUCTURE_TYPE_MEMORY_ALLOCATE_INFO, nullptr, req.size, type};
        CHECK(vkAllocateMemory(device, &ai, nullptr, &r.memory));
        CHECK(vkBindBufferMemory(device, r.buffer, r.memory, 0));
        void* mapped;
        CHECK(vkMapMemory(device, r.memory, 0, VK_WHOLE_SIZE, 0, &mapped));
        r.data = static_cast<uint8_t*>(mapped);
        const std::vector<char> before = ReadFile(in + "/region" + std::to_string(i) + ".before");
        std::memcpy(r.data, before.data(), std::min<size_t>(before.size(), r.size));
        if (zero_margin) {
            std::vector<uint8_t> covered(r.size, 0);
            for (const Binding& b : bindings) {
                if (b.region == i) {
                    std::fill(covered.begin() + b.offset,
                              covered.begin() + std::min<uint64_t>(r.size, b.offset + b.range), 1);
                }
            }
            for (uint64_t byte = 0; byte < r.size; ++byte) {
                if (!covered[byte]) {
                    r.data[byte] = 0;
                }
            }
        }
    }

    std::sort(bindings.begin(), bindings.end(),
              [](const Binding& a, const Binding& b) { return a.binding < b.binding; });
    std::vector<VkDescriptorSetLayoutBinding> layout_bindings;
    for (const Binding& b : bindings) {
        layout_bindings.push_back({b.binding, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, 1,
                                   VK_SHADER_STAGE_COMPUTE_BIT, nullptr});
    }
    const VkDescriptorSetLayoutCreateInfo set_ci{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_LAYOUT_CREATE_INFO,
                                                 nullptr, 0, uint32_t(layout_bindings.size()),
                                                 layout_bindings.data()};
    VkDescriptorSetLayout set_layout;
    CHECK(vkCreateDescriptorSetLayout(device, &set_ci, nullptr, &set_layout));
    const VkPushConstantRange push_range{VK_SHADER_STAGE_COMPUTE_BIT, 0, uint32_t(push.size())};
    const VkPipelineLayoutCreateInfo layout_ci{VK_STRUCTURE_TYPE_PIPELINE_LAYOUT_CREATE_INFO, nullptr,
                                               0, 1, &set_layout, 1, &push_range};
    VkPipelineLayout layout;
    CHECK(vkCreatePipelineLayout(device, &layout_ci, nullptr, &layout));
    const VkShaderModuleCreateInfo module_ci{VK_STRUCTURE_TYPE_SHADER_MODULE_CREATE_INFO, nullptr, 0,
                                             code.size(),
                                             reinterpret_cast<const uint32_t*>(code.data())};
    VkShaderModule module;
    CHECK(vkCreateShaderModule(device, &module_ci, nullptr, &module));
    const VkComputePipelineCreateInfo pipe_ci{
        VK_STRUCTURE_TYPE_COMPUTE_PIPELINE_CREATE_INFO,
        nullptr,
        0,
        {VK_STRUCTURE_TYPE_PIPELINE_SHADER_STAGE_CREATE_INFO, nullptr, 0,
         VK_SHADER_STAGE_COMPUTE_BIT, module, "main", nullptr},
        layout,
        VK_NULL_HANDLE,
        0};
    VkPipeline pipeline;
    CHECK(vkCreateComputePipelines(device, VK_NULL_HANDLE, 1, &pipe_ci, nullptr, &pipeline));

    const VkDescriptorPoolSize pool_size{VK_DESCRIPTOR_TYPE_STORAGE_BUFFER,
                                         uint32_t(bindings.size())};
    const VkDescriptorPoolCreateInfo pool_ci{VK_STRUCTURE_TYPE_DESCRIPTOR_POOL_CREATE_INFO, nullptr,
                                             0, 1, 1, &pool_size};
    VkDescriptorPool pool;
    CHECK(vkCreateDescriptorPool(device, &pool_ci, nullptr, &pool));
    const VkDescriptorSetAllocateInfo set_ai{VK_STRUCTURE_TYPE_DESCRIPTOR_SET_ALLOCATE_INFO, nullptr,
                                             pool, 1, &set_layout};
    VkDescriptorSet set;
    CHECK(vkAllocateDescriptorSets(device, &set_ai, &set));
    std::vector<VkDescriptorBufferInfo> infos;
    std::vector<VkWriteDescriptorSet> writes;
    infos.reserve(bindings.size());
    for (const Binding& b : bindings) {
        infos.push_back({regions[b.region].buffer, b.offset, b.range});
        writes.push_back({VK_STRUCTURE_TYPE_WRITE_DESCRIPTOR_SET, nullptr, set, b.binding, 0, 1,
                          VK_DESCRIPTOR_TYPE_STORAGE_BUFFER, nullptr, &infos.back(), nullptr});
    }
    vkUpdateDescriptorSets(device, uint32_t(writes.size()), writes.data(), 0, nullptr);

    const VkCommandPoolCreateInfo cpool_ci{VK_STRUCTURE_TYPE_COMMAND_POOL_CREATE_INFO, nullptr,
                                           VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT, 0};
    VkCommandPool cpool;
    CHECK(vkCreateCommandPool(device, &cpool_ci, nullptr, &cpool));
    const VkCommandBufferAllocateInfo cb_ai{VK_STRUCTURE_TYPE_COMMAND_BUFFER_ALLOCATE_INFO, nullptr,
                                            cpool, VK_COMMAND_BUFFER_LEVEL_PRIMARY, 1};
    VkCommandBuffer cb;
    CHECK(vkAllocateCommandBuffers(device, &cb_ai, &cb));

    std::filesystem::create_directories(out);
    for (int i = 0; i < iterations; ++i) {
        const VkCommandBufferBeginInfo begin{VK_STRUCTURE_TYPE_COMMAND_BUFFER_BEGIN_INFO};
        CHECK(vkBeginCommandBuffer(cb, &begin));
        vkCmdBindPipeline(cb, VK_PIPELINE_BIND_POINT_COMPUTE, pipeline);
        vkCmdBindDescriptorSets(cb, VK_PIPELINE_BIND_POINT_COMPUTE, layout, 0, 1, &set, 0, nullptr);
        vkCmdPushConstants(cb, layout, VK_SHADER_STAGE_COMPUTE_BIT, 0, uint32_t(push.size()),
                           push.data());
        vkCmdDispatch(cb, dims[0], dims[1], dims[2]);
        const VkMemoryBarrier barrier{VK_STRUCTURE_TYPE_MEMORY_BARRIER, nullptr,
                                      VK_ACCESS_SHADER_WRITE_BIT, VK_ACCESS_HOST_READ_BIT};
        vkCmdPipelineBarrier(cb, VK_PIPELINE_STAGE_COMPUTE_SHADER_BIT, VK_PIPELINE_STAGE_HOST_BIT, 0,
                             1, &barrier, 0, nullptr, 0, nullptr);
        CHECK(vkEndCommandBuffer(cb));
        const VkSubmitInfo submit{VK_STRUCTURE_TYPE_SUBMIT_INFO, nullptr, 0, nullptr, nullptr, 1, &cb};
        CHECK(vkQueueSubmit(queue, 1, &submit, VK_NULL_HANDLE));
        CHECK(vkQueueWaitIdle(queue));
        for (size_t k = 0; k < regions.size(); ++k) {
            std::ofstream f(out + "/region" + std::to_string(k) + "." + std::to_string(i),
                            std::ios::binary);
            f.write(reinterpret_cast<const char*>(regions[k].data), std::streamsize(regions[k].size));
        }
    }
    return 0;
}
