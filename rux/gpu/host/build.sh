#!/bin/sh
# rux/gpu/host/build.sh WGPU_DIR [OUT_DIR]: build librux_gpu.so, the C bridge of `--gpu=wgpu`, against wgpu-native.
# WGPU_DIR is an unpacked wgpu-native release (include/webgpu/webgpu.h, include/webgpu/wgpu.h, lib/libwgpu_native.so)
# or the `resources` folder of the Python package `wgpu` (webgpu.h, wgpu.h, libwgpu_native-release.so).
# OUT_DIR is rux/build/gpu by default. Run a program built with `--gpu=wgpu` with LD_LIBRARY_PATH=OUT_DIR.
set -eu
S=$(cd "$(dirname "$0")" && pwd)
[ $# -ge 1 ] || { echo "usage: build.sh WGPU_DIR [OUT_DIR]" >&2; exit 2; }
W=$(cd "$1" && pwd)
O=${2:-$S/../../build/gpu}
mkdir -p "$O"
if [ -f "$W/include/webgpu/webgpu.h" ]; then
  INC=$W/include/webgpu
  LIB=$W/lib/libwgpu_native.so
else
  INC=$W
  LIB=$W/libwgpu_native-release.so
fi
[ -f "$INC/webgpu.h" ] && [ -f "$LIB" ] || { echo "build.sh: no webgpu.h and libwgpu_native in $W" >&2; exit 1; }
${CC:-cc} -std=c11 -O2 -Wall -Wextra -Werror -shared -fPIC "-I$INC" -o "$O/librux_gpu.so" "$S/rux_gpu.c" \
  "$LIB" "-Wl,-rpath,$(dirname "$LIB")"
echo "built $O/librux_gpu.so"
