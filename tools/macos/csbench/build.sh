#!/usr/bin/env bash
# Builds cs-replay (x86_64, like the game, so MoltenVK compiles for it in the same way) into out/.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
sdk=${VULKAN_SDK:-$HOME/VulkanSDK/1.4.363.0/macOS}
mkdir -p "$root/out"
clang++ -arch x86_64 -std=c++20 -O1 -Wall -Werror -I"$sdk/include" "$here/cs_replay.cpp" \
    -L"$sdk/lib" -lvulkan -Wl,-rpath,"$sdk/lib" -o "$root/out/cs-replay"
echo "Built $root/out/cs-replay"
echo "Run with VK_DRIVER_FILES=$sdk/share/vulkan/icd.d/MoltenVK_icd.json"
