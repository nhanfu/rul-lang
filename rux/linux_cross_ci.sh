#!/bin/sh
# rux/linux_cross_ci.sh: CI job linux-cross (ubuntu-latest). No Rust: the seed binaries in
# rux/seed build the Rul toolchain (bootstrap.sh), which then compiles every golden program
# (golden/aarch64/cases.txt) to an AArch64 Mach-O image (the macOS variant of the AArch64 backend)
# and, unless SELFHOST_PE=0, to an x86_64 PE32+ image (M6, structure checked; behaviour is PENDING-CI). Each image must pass
# the structure checks; the images are left in $1 (default: ci-images) for the run jobs.
# Usage: sh rux/linux_cross_ci.sh [outdir]
set -eu
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/rux
OUT=${1:-ci-images}
case "$OUT" in /*) ;; *) OUT=$(pwd)/$OUT ;; esac
mkdir -p "$OUT/macho" "$OUT/pe"
: > "$OUT/expected.txt"
sh "$S/bootstrap.sh" < /dev/null
ASM=$S/build/asm; VFY=$S/build/vfy; X64=$S/build/x64
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T"
sed 's/^const TARGET_DARWIN = 0$/const TARGET_DARWIN = 1/' "$S/aarch64.rux" | "$S/build/rux" aarch64.rux "--lib=$R/stdlib" "--lib=$S" | "$ASM" > m.rl && "$VFY" < m.rl > m.vrl && "$X64" < m.vrl > a64m && chmod +x a64m
if [ "${SELFHOST_PE:-1}" = 1 ]; then
sed 's/^const TARGET_WIN = 0$/const TARGET_WIN = 1/' "$S/x64.rux" | "$S/build/rux" x64.rux "--lib=$R/stdlib" "--lib=$S" > w.rul
"$ASM" < w.rul > w.rl && "$VFY" < w.rl > w.vrl && "$X64" < w.vrl > wpe && chmod +x wpe
fi
fail=0
while read -r rel want args; do
  stem=$(basename "$rel" .rul)
  # arena programs (ArenaInput) are Linux-only until M5 (macOS) and M6 (PE) have the arena path
  grep -q ArenaInput "$R/$rel" && continue
  "$ASM" < "$R/$rel" > p.rl && "$VFY" < p.rl > p.vrl
  ./a64m < p.vrl > "$OUT/macho/$stem" && chmod +x "$OUT/macho/$stem"
  python3 -I "$S/check_macho.py" verify "$OUT/macho/$stem" > /dev/null || { echo "FAIL macho $stem"; fail=1; }
  if [ "${SELFHOST_PE:-1}" = 1 ]; then
    ./wpe < p.vrl > "$OUT/pe/$stem.exe"
    python3 -I "$S/check_pe.py" verify "$OUT/pe/$stem.exe" > /dev/null || { echo "FAIL pe $stem"; fail=1; }
  fi
  echo "$stem $want" >> "$OUT/expected.txt"
done < "$S/golden/aarch64/cases.txt"
if [ "${SELFHOST_PE:-1}" = 1 ]; then
  # the argv table of the PE image: RT_ARGC = argc - 1, RT_ARGV = argv[1] (behaviour: windows-run)
  python3 -I "$S/check_win_argc.py" structure "$OUT/pe/argc_exit.exe" || fail=1
fi
cp "$S/golden/aarch64/cases.txt" "$OUT/cases.txt"
exit $fail
