#!/bin/sh
# rux/check_gpu.sh: the GPU gate (doc/design/gpu-rux.md). Run after rux/bootstrap.sh.
#   G1  every rux/tests/gpu/err_*.rux is refused with the text of its `# expect-error:` line
#   G2  every other program compiles (proved) and runs on the CPU simulator with exit status `# expect-exit:` (default 0),
#       built with the options of its `# rulc-flags:` line. A program without one also runs with --gpu-order=reverse
#       and --gpu-order=interleave, and must give the same exit status and output. A `# check: SCRIPT` line names a
#       Python script that checks its output (SCRIPT SIM.out, relative to the repository)
#   G3  a program that prints `run`, `in` and `out` lines: its WGSL runs on a GPU adapter and gives the same results
#       (rux/gpu/wgsl_check.py; needs the Python package wgpu and a Vulkan, Metal or D3D12 adapter, lavapipe is one).
#       A program with a `gpu struct` also has the offsets of every struct checked against the shader compiler's
#       (rux/gpu/layout_check.py). Without them G3 is SKIPPED, unless --need-wgsl is given.
#   G4  every program of G2, built with `--gpu=wgpu`, has the same exit status and output on the adapter as on the
#       simulator (an f32 within 4 ulp; on a `sum` or `dot` line within 64 ulp, since a driver may reorder a sum). The host library is built from rux/gpu/host against wgpu-native, taken from
#       $WGPU_NATIVE_DIR or else from the Python package wgpu. Without them G4 is SKIPPED, unless --need-host is given.
#   A program with a `# wgsl-skip: REASON` line is not compared on the WGSL or the wgpu host (the reason says why, e.g. fma.rux:
#       WGSL has no NoContraction); it is counted as wgsl_marked, not as a missing tool, and its SPIR-V still runs.
#   G5  every program of G2 with a gpu kernel: its SPIR-V passes spirv-val (SPIRV-Tools), and built with --gpu=vulkan it
#       has the same exit status and output on the Vulkan device as on the simulator (compared as in G4; the programs
#       without a kernel run too, for gpu_sum, gpu_min and gpu_max). The host library is rux/gpu/host/rux_gpu_vk.c
#       (needs the Vulkan headers and libvulkan). A part whose tool is missing is SKIPPED, unless --need-vulkan is given.
S=$(cd "$(dirname "$0")" && pwd)
B=$S/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
need=0
needhost=0
needvk=0
for a in "$@"; do
  case $a in
    --need-wgsl) need=1 ;;
    --need-host) needhost=1 ;;
    --need-vulkan) needvk=1 ;;
    *) echo "usage: check_gpu.sh [--need-wgsl] [--need-host] [--need-vulkan]" >&2; exit 2 ;;
  esac
done
PY=${PYTHON:-python3}
have=0
"$PY" -I -c 'import wgpu; assert wgpu.gpu.request_adapter_sync()' > /dev/null 2>&1 && have=1
WD=${WGPU_NATIVE_DIR:-}
[ -n "$WD" ] || WD=$("$PY" -I -c 'import os, wgpu; print(os.path.join(os.path.dirname(wgpu.__file__), "resources"))' 2> /dev/null)
host=0
if [ -n "$WD" ]; then
  if sh "$S/gpu/host/build.sh" "$WD" "$W/lib" > "$W/host.log" 2>&1; then
    host=1
  else
    echo "  host library not built: $(head -n 3 "$W/host.log")"
  fi
fi
vk=0
if sh "$S/gpu/host/build_vk.sh" "$W/libvk" > "$W/hostvk.log" 2>&1; then
  vk=1
else
  echo "  Vulkan host library not built: $(head -n 3 "$W/hostvk.log")"
fi
val=0
command -v spirv-val > /dev/null 2>&1 && val=1
spirv=0
onvk=0
vkskipped=0
pass=0
fail=0
wgsl=0
layout=0
ordered=0
skipped=0
onhost=0
hostskipped=0
wskipped=0
# same FILE FILE: the same words. An integer must be equal. An f32 is printed as its number times 65536 with an
# `f` after it (the test programs use numf): within 1 plus 4 ulp of an f32 (64 ulp on a `sum` or `dot` line)
same() {
  awk '
    NR == FNR { line[FNR] = $0; n = FNR; next }
    {
      m = FNR
      k = split(line[FNR], a)
      if (k != NF) { bad = 1; exit }
      for (i = 1; i <= NF; i++) {
        if ($i == a[i]) continue
        if ($i !~ /^-?[0-9]+f$/ || a[i] !~ /^-?[0-9]+f$/) { bad = 1; exit }
        x = $i; sub(/f$/, "", x)
        y = a[i]; sub(/f$/, "", y)
        d = x - y; if (d < 0) d = -d
        v = y; if (v < 0) v = -v
        if (d > 1 + v / (($1 == "sum" || $1 == "dot") ? 131072 : 2097152)) { bad = 1; exit }
      }
    }
    END { exit (bad || m != n) }
  ' "$1" "$2"
}
bad() { echo "FAIL $1: $2"; fail=$((fail + 1)); }
for f in "$S"/tests/gpu/*.rux; do
  n=$(basename "$f" .rux)
  case $n in
    err_*)
      want=$(sed -n 's/^# expect-error: //p' "$f")
      if "$B/rulc" "$f" "$W/$n" > "$W/$n.log" 2>&1; then
        bad "$n" "compiled, but must be refused"
      elif ! grep -qF -- "$want" "$W/$n.log"; then
        bad "$n" "refused with another message: $(head -n 1 "$W/$n.log")"
      else
        pass=$((pass + 1))
      fi ;;
    *)
      wg=
      spv=
      grep -q '^gpu kernel' "$f" && wg=--wgsl=$W/$n.wgsl && spv=--spirv=$W/$n.spv
      flags=$(sed -n 's/^# rulc-flags: //p' "$f")
      # `# wgsl-skip: REASON`: the WGSL and the wgpu host are not compared for this program (the reason says why);
      # its SPIR-V and the Vulkan device still are
      wskip=$(sed -n 's/^# wgsl-skip: //p' "$f")
      # shellcheck disable=SC2086
      if ! "$B/rulc" $flags ${wg:+"$wg"} ${spv:+"$spv"} "$f" "$W/$n" > "$W/$n.log" 2>&1; then
        bad "$n" "does not compile: $(head -n 3 "$W/$n.log")"
        continue
      fi
      want=$(sed -n 's/^# expect-exit: //p' "$f")
      "$W/$n" > "$W/$n.out"
      got=$?
      if [ "$got" != "${want:-0}" ]; then
        bad "$n" "exit status $got, expected ${want:-0}"
        continue
      fi
      pass=$((pass + 1))
      check=$(sed -n 's/^# check: //p' "$f")
      if [ -n "$check" ]; then
        if "$PY" -I "$S/../$check" "$W/$n.out" > "$W/$n.log" 2>&1; then
          echo "  check $n: $(tail -n 1 "$W/$n.log")"
        else
          bad "$n" "$check: $(tail -n 3 "$W/$n.log")"
        fi
      fi
      if [ -z "$flags" ]; then
        for o in reverse interleave; do
          if ! "$B/rulc" --gpu-order=$o "$f" "$W/$n.$o" > "$W/$n.log" 2>&1; then
            bad "$n" "does not compile with --gpu-order=$o: $(head -n 3 "$W/$n.log")"
          else
            "$W/$n.$o" > "$W/$n.$o.out"
            ogot=$?
            if [ "$ogot" != "$got" ] || ! cmp -s "$W/$n.out" "$W/$n.$o.out"; then
              bad "$n" "another result with --gpu-order=$o (exit $ogot)"
            else
              ordered=$((ordered + 1))
            fi
          fi
        done
      fi
      if [ -z "$flags" ]; then
        if [ -n "$spv" ]; then
          if [ $val = 0 ]; then
            vkskipped=$((vkskipped + 1))
          elif spirv-val --target-env vulkan1.1 "$W/$n.spv" > "$W/$n.log" 2>&1; then
            spirv=$((spirv + 1))
          else
            bad "$n" "spirv-val refuses the module: $(head -n 3 "$W/$n.log")"
          fi
        fi
        if [ $vk = 0 ]; then
          vkskipped=$((vkskipped + 1))
        elif ! "$B/rulc" --gpu=vulkan "$f" "$W/$n.vk" > "$W/$n.log" 2>&1; then
          bad "$n" "does not compile with --gpu=vulkan: $(head -n 3 "$W/$n.log")"
        else
          LD_LIBRARY_PATH=$W/libvk "$W/$n.vk" > "$W/$n.vout" 2> "$W/$n.log"
          vgot=$?
          if [ "$vgot" != "$got" ]; then
            bad "$n" "exit status $vgot on Vulkan, $got on the simulator: $(head -n 3 "$W/$n.log")"
          elif ! cmp -s "$W/$n.out" "$W/$n.vout" && ! same "$W/$n.out" "$W/$n.vout"; then
            bad "$n" "output on Vulkan differs from the simulator"
          else
            onvk=$((onvk + 1))
          fi
        fi
      fi
      if [ -n "$flags" ]; then
        continue  # the simulator options do not apply to the adapter
      elif [ -n "$wskip" ]; then
        wskipped=$((wskipped + 1))
      elif [ $host = 0 ]; then
        hostskipped=$((hostskipped + 1))
      elif ! "$B/rulc" --gpu=wgpu "$f" "$W/$n.host" > "$W/$n.log" 2>&1; then
        bad "$n" "does not compile with --gpu=wgpu: $(head -n 3 "$W/$n.log")"
      else
        LD_LIBRARY_PATH=$W/lib "$W/$n.host" > "$W/$n.hout" 2> "$W/$n.log"
        hgot=$?
        if [ "$hgot" != "$got" ]; then
          bad "$n" "exit status $hgot on the adapter, $got on the simulator: $(head -n 3 "$W/$n.log")"
        elif ! cmp -s "$W/$n.out" "$W/$n.hout" && ! same "$W/$n.out" "$W/$n.hout"; then
          bad "$n" "output on the adapter differs from the simulator"
        else
          onhost=$((onhost + 1))
        fi
      fi
      if [ -n "$wg" ] && grep -q '^// leaf ' "$W/$n.wgsl"; then
        if [ $have = 0 ]; then
          skipped=$((skipped + 1))
        elif "$PY" -I "$S/gpu/layout_check.py" "$W/$n.wgsl" > "$W/$n.log" 2>&1; then
          echo "  layout $n: $(tail -n 1 "$W/$n.log")"
          layout=$((layout + 1))
        else
          bad "$n" "a struct offset differs: $(tail -n 5 "$W/$n.log")"
        fi
      fi
      grep -q '^run ' "$W/$n.out" || continue
      if [ -n "$wskip" ]; then
        wskipped=$((wskipped + 1))
      elif [ $have = 0 ]; then
        skipped=$((skipped + 1))
      elif "$PY" -I "$S/gpu/wgsl_check.py" "$W/$n.wgsl" "$W/$n.out" > "$W/$n.log" 2>&1; then
        echo "  wgsl $n: $(tail -n 1 "$W/$n.log")"
        wgsl=$((wgsl + 1))
      else
        bad "$n" "WGSL differs: $(tail -n 5 "$W/$n.log")"
      fi ;;
  esac
done
echo "gpu: pass=$pass ordered=$ordered wgsl=$wgsl layout=$layout wgsl_skipped=$skipped wgsl_marked=$wskipped host=$onhost host_skipped=$hostskipped spirv=$spirv vulkan=$onvk vulkan_skipped=$vkskipped fail=$fail"
[ $need = 1 ] && [ $skipped != 0 ] && { echo "gpu: no adapter for the WGSL part"; exit 1; }
[ $needhost = 1 ] && [ $hostskipped != 0 ] && { echo "gpu: no host library for the adapter part"; exit 1; }
[ $needvk = 1 ] && [ $vkskipped != 0 ] && { echo "gpu: no spirv-val or no Vulkan host library for the SPIR-V part"; exit 1; }
[ $fail = 0 ]
