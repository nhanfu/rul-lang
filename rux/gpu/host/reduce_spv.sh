#!/bin/sh
# rux/gpu/host/reduce_spv.sh: write reduce_spv.h from reduce.spvasm (needs spirv-as and spirv-val, from SPIRV-Tools).
set -eu
S=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp)
trap 'rm -f "$T"' EXIT
spirv-as --target-env vulkan1.1 "$S/reduce.spvasm" -o "$T"
spirv-val --target-env vulkan1.1 "$T"
{
  echo "/* made by reduce_spv.sh from reduce.spvasm; do not edit */"
  echo "static const uint32_t REDUCE_SPV[] = {"
  od -An -v -tx4 "$T" | awk '{ printf "   "; for (i = 1; i <= NF; i++) printf " 0x%s,", $i; print "" }'
  echo "};"
} > "$S/reduce_spv.h"
