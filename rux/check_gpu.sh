#!/bin/sh
# rux/check_gpu.sh: the GPU gate (doc/design/gpu-rux.md). Run after rux/bootstrap.sh.
#   G1  every rux/tests/gpu/err_*.rux is refused with the text of its `# expect-error:` line
#   G2  every other program compiles (proved) and runs on the CPU simulator with exit status `# expect-exit:` (default 0)
#   G3  a program that prints `run`, `in` and `out` lines: its WGSL runs on a GPU adapter and gives the same results
#       (rux/gpu/wgsl_check.py; needs the Python package wgpu and a Vulkan, Metal or D3D12 adapter, lavapipe is one).
#       Without them G3 is SKIPPED, unless --need-wgsl is given.
S=$(cd "$(dirname "$0")" && pwd)
B=$S/build
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
need=0
[ "${1:-}" = --need-wgsl ] && need=1
PY=${PYTHON:-python3}
have=0
"$PY" -I -c 'import wgpu; assert wgpu.gpu.request_adapter_sync()' > /dev/null 2>&1 && have=1
pass=0
fail=0
wgsl=0
skipped=0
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
      if ! "$B/rulc" "--wgsl=$W/$n.wgsl" "$f" "$W/$n" > "$W/$n.log" 2>&1; then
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
      grep -q '^run ' "$W/$n.out" || continue
      if [ $have = 0 ]; then
        skipped=$((skipped + 1))
      elif "$PY" -I "$S/gpu/wgsl_check.py" "$W/$n.wgsl" "$W/$n.out" > "$W/$n.log" 2>&1; then
        echo "  wgsl $n: $(tail -n 1 "$W/$n.log")"
        wgsl=$((wgsl + 1))
      else
        bad "$n" "WGSL differs: $(tail -n 5 "$W/$n.log")"
      fi ;;
  esac
done
echo "gpu: pass=$pass wgsl=$wgsl wgsl_skipped=$skipped fail=$fail"
[ $need = 1 ] && [ $skipped != 0 ] && { echo "gpu: no adapter for the WGSL part"; exit 1; }
[ $fail = 0 ]
