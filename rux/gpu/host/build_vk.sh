#!/bin/sh
# rux/gpu/host/build_vk.sh [OUT_DIR]: build librux_gpu.so, the C bridge of `--gpu=vulkan`, against the Vulkan loader.
# Needs the Vulkan headers and libvulkan (Debian and Ubuntu: libvulkan-dev) and, to run, a Vulkan 1.1 driver.
# OUT_DIR is rux/build/gpu-vk by default. Run a program built with `--gpu=vulkan` with LD_LIBRARY_PATH=OUT_DIR.
set -eu
S=$(cd "$(dirname "$0")" && pwd)
O=${1:-$S/../../build/gpu-vk}
mkdir -p "$O"
${CC:-cc} -std=c11 -O2 -Wall -Wextra -Werror -shared -fPIC -o "$O/librux_gpu.so" "$S/rux_gpu_vk.c" -lvulkan
echo "built $O/librux_gpu.so"
