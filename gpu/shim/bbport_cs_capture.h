// bbport diagnosis (macOS, M7 round 13): capture everything one compute dispatch reads and writes,
// so it can be replayed offline (tools/macos/csbench). Off unless BB_CS_CAPTURE is set.
//   BB_CS_CAPTURE=<hash>,...      compute shaders to capture
//   BB_CS_CAPTURE_DIR=<dir>       output (default cs-capture); one folder <hash>_<n> per dispatch
//   BB_CS_CAPTURE_TRIGGER=<file>  capture when this file appears (it is removed), else
//   BB_CS_CAPTURE_SKIP=<n>        capture after the first n dispatches of each shader
//   BB_CS_CAPTURE_COUNT=<n>       dispatches to capture per shader, default 1
// Only storage-buffer shaders. Every bound range is copied with up to 64 KiB of its Vulkan buffer
// on each side (what an out-of-range access reaches), before and after the dispatch; overlapping
// bindings share one region, so the replay keeps their aliasing. The capture adds full barriers
// around the dispatch and waits for the GPU.
#pragma once

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <map>
#include <memory>
#include <string>
#include <vector>

#include "video_core/buffer_cache/buffer.h"
#include "video_core/renderer_vulkan/vk_scheduler.h"

namespace BbCsCapture {

struct Binding {
    u32 binding;
    VkBuffer buffer;
    u64 offset;       // in the Vulkan buffer
    u64 range;        // bytes
    u64 buffer_size;  // 0: no margin
    u64 guest;        // guest address, 0 for host data
    bool written;
    u32 region{};
};

struct Region {
    VkBuffer buffer;
    u64 begin, end, staging;
};

struct Capture {
    std::string dir;
    u32 hash;
    std::vector<Binding> bindings;
    std::vector<Region> regions;
    std::unique_ptr<VideoCore::Buffer> before, after;
};

inline bool Listed(u32 hash) {
    static const std::vector<u32> list = [] {
        std::vector<u32> hashes;
        if (const char* env = std::getenv("BB_CS_CAPTURE")) {
            for (const char* p = env; *p;) {
                char* end;
                const unsigned long long value = std::strtoull(p, &end, 16);
                if (end == p) {
                    break;
                }
                hashes.push_back(static_cast<u32>(value));
                p = *end == ',' ? end + 1 : end;
            }
        }
        return hashes;
    }();
    return std::ranges::find(list, hash) != list.end();
}

inline u64& ArmedGeneration() {
    static u64 generation = 0;
    return generation;
}

// GPU command thread / recording thread, one at a time.
inline bool Wanted(u32 hash, u32& index) {
    if (!Listed(hash)) {
        return false;
    }
    static const char* trigger = std::getenv("BB_CS_CAPTURE_TRIGGER");
    static const auto number = [](const char* name, u64 fallback) {
        const char* env = std::getenv(name);
        return env ? std::strtoull(env, nullptr, 10) : fallback;
    };
    static const u64 count = number("BB_CS_CAPTURE_COUNT", 1);
    static const u64 skip = number("BB_CS_CAPTURE_SKIP", 0);
    static std::map<u32, u64> seen, left, taken;
    ++seen[hash];
    if (trigger) {
        static u64 calls = 0;
        std::error_code ec;
        if ((++calls & 31) == 0 && std::filesystem::exists(trigger, ec)) {
            std::filesystem::remove(trigger, ec);
            left.clear();
            ++ArmedGeneration();
        }
        static std::map<u32, u64> generation;
        if (generation[hash] != ArmedGeneration()) {
            generation[hash] = ArmedGeneration();
            left[hash] = count;
        }
        if (!left[hash]) {
            return false;
        }
        --left[hash];
    } else if (seen[hash] <= skip || taken[hash] >= count) {
        return false;
    }
    index = static_cast<u32>(taken[hash]++);
    return true;
}

/// Copies the bound regions into `after` or `before`; full barriers on both sides.
inline void RecordCopy(const std::shared_ptr<Capture>& capture, Vulkan::Scheduler& scheduler,
                       bool after) {
    scheduler.Record([capture, after](vk::CommandBuffer cmdbuf) {
        const vk::MemoryBarrier2 barrier = {
            .srcStageMask = vk::PipelineStageFlagBits2::eAllCommands,
            .srcAccessMask = vk::AccessFlagBits2::eMemoryWrite | vk::AccessFlagBits2::eMemoryRead,
            .dstStageMask = vk::PipelineStageFlagBits2::eAllCommands,
            .dstAccessMask = vk::AccessFlagBits2::eMemoryRead | vk::AccessFlagBits2::eMemoryWrite,
        };
        const vk::DependencyInfo dependency{.memoryBarrierCount = 1, .pMemoryBarriers = &barrier};
        cmdbuf.pipelineBarrier2(dependency);
        const auto& staging = after ? capture->after : capture->before;
        for (const Region& region : capture->regions) {
            const vk::BufferCopy copy{region.begin, region.staging, region.end - region.begin};
            cmdbuf.copyBuffer(vk::Buffer{region.buffer}, staging->Handle(), copy);
        }
        cmdbuf.pipelineBarrier2(dependency);
    });
}

/// Before the dispatch: lays out the regions and records the copy of the inputs.
inline std::shared_ptr<Capture> Begin(const Vulkan::Instance& instance, Vulkan::Scheduler& scheduler,
                                      u32 hash, u32 index, std::vector<Binding> bindings) {
    auto capture = std::make_shared<Capture>();
    const char* root = std::getenv("BB_CS_CAPTURE_DIR");
    char name[32];
    std::snprintf(name, sizeof(name), "%08x_%u", hash, index);
    capture->dir = std::string(root ? root : "cs-capture") + "/" + name;
    capture->hash = hash;
    capture->bindings = std::move(bindings);

    constexpr u64 Margin = 64 * 1024;
    std::vector<u32> order(capture->bindings.size());
    for (u32 i = 0; i < order.size(); ++i) {
        order[i] = i;
    }
    const auto range_of = [&](const Binding& b) {
        const u64 margin = b.buffer_size ? Margin : 0;
        const u64 begin = (b.offset > margin ? b.offset - margin : 0) & ~u64{255};
        u64 end = b.offset + b.range + margin;
        if (b.buffer_size) {
            end = std::min(end, b.buffer_size);
        }
        return std::pair{begin, end};
    };
    std::ranges::sort(order, [&](u32 a, u32 b) {
        const Binding &x = capture->bindings[a], &y = capture->bindings[b];
        return std::pair{x.buffer, range_of(x).first} < std::pair{y.buffer, range_of(y).first};
    });
    for (const u32 i : order) {
        Binding& b = capture->bindings[i];
        const auto [begin, end] = range_of(b);
        if (capture->regions.empty() || capture->regions.back().buffer != b.buffer ||
            capture->regions.back().end < begin) {
            capture->regions.push_back({b.buffer, begin, end, 0});
        } else {
            capture->regions.back().end = std::max(capture->regions.back().end, end);
        }
        b.region = static_cast<u32>(capture->regions.size() - 1);
    }
    u64 total = 0;
    for (Region& region : capture->regions) {
        region.staging = total;
        total += (region.end - region.begin + 255) & ~u64{255};
    }
    capture->before = std::make_unique<VideoCore::Buffer>(instance, 0, total,
                                                          VideoCore::MemoryType::HostCached);
    capture->after = std::make_unique<VideoCore::Buffer>(instance, 0, total,
                                                         VideoCore::MemoryType::HostCached);
    RecordCopy(capture, scheduler, false);
    return capture;
}

/// After the dispatch: records the copy of the outputs, waits and writes the folder.
inline void End(const std::shared_ptr<Capture>& capture, Vulkan::Scheduler& scheduler,
                const void* push, size_t push_size, u32 dim_x, u32 dim_y, u32 dim_z) {
    RecordCopy(capture, scheduler, true);
    scheduler.Finish();
    std::error_code ec;
    std::filesystem::create_directories(capture->dir, ec);
    const auto write = [&](const std::string& file, const void* data, size_t size) {
        if (FILE* f = std::fopen((capture->dir + "/" + file).c_str(), "wb")) {
            std::fwrite(data, 1, size, f);
            std::fclose(f);
        }
    };
    capture->before->Invalidate(0, capture->before->SizeBytes());
    capture->after->Invalidate(0, capture->after->SizeBytes());
    std::string manifest = "hash " + std::to_string(capture->hash) + "\ndims " +
                           std::to_string(dim_x) + " " + std::to_string(dim_y) + " " +
                           std::to_string(dim_z) + "\n";
    for (u32 i = 0; i < capture->regions.size(); ++i) {
        const Region& region = capture->regions[i];
        const u64 size = region.end - region.begin;
        manifest += "region " + std::to_string(i) + " " + std::to_string(size) + "\n";
        write("region" + std::to_string(i) + ".before",
              capture->before->mapped_data.data() + region.staging, size);
        write("region" + std::to_string(i) + ".after",
              capture->after->mapped_data.data() + region.staging, size);
    }
    for (const Binding& b : capture->bindings) {
        char line[160];
        std::snprintf(line, sizeof(line), "binding %u %u %llu %llu %llx %d\n", b.binding, b.region,
                      static_cast<unsigned long long>(b.offset - capture->regions[b.region].begin),
                      static_cast<unsigned long long>(b.range),
                      static_cast<unsigned long long>(b.guest), int(b.written));
        manifest += line;
    }
    write("push.bin", push, push_size);
    write("manifest.txt", manifest.data(), manifest.size());
    std::printf("CS capture: %s (%zu bindings, %zu regions)\n", capture->dir.c_str(),
                capture->bindings.size(), capture->regions.size());
    std::fflush(stdout);
}

} // namespace BbCsCapture
