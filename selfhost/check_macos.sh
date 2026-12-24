#!/bin/sh
# selfhost/check_macos.sh: AArch64 macOS (Mach-O 64) images from the Rul backend (M5).
#
# 1. Build: the macOS variant selfhost/aarch64.rux with TARGET_DARWIN = 1 is compiled with asm, vfy and x64 (selfhost/build).
# 2. Structure: every program in golden/aarch64/cases.txt is compiled with asm, vfy and the
#    backend in `macos` mode. The image must parse as MH_EXECUTE for CPU_TYPE_ARM64, its ad-hoc
#    code signature must hash every page correctly (check_macho.py verify), and its summary
#    (segments, sections, dylibs, imports, exports, code signature) must equal the summary of
#    the Rust oracle in golden/aarch64-macos/<stem>.summary.
# 3. Behaviour: runs only on macOS arm64 (uname -s Darwin, uname -m arm64): stdout, stderr and
#    exit code must match golden/aarch64/out. Elsewhere this is reported as PENDING-CI.
# Usage: selfhost/check_macos.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/selfhost
ASM=${ASM:-$S/build/asm}; VFY=${VFY:-$S/build/vfy}; X64=${X64:-$S/build/x64}
G=$S/golden
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1
sed 's/^const TARGET_DARWIN = 0$/const TARGET_DARWIN = 1/' "$S/aarch64.rux" | "$S/build/rux" aarch64.rux "--lib=$R/stdlib" | "$ASM" > m.rl && "$VFY" < m.rl > m.vrl && "$X64" < m.vrl > a64m && chmod +x a64m \
  || { echo "backend build failed"; exit 1; }
echo "backend: ok ($(wc -c < a64m) bytes)"
bad=0; ok=0; pend=0
host="$(uname -s)/$(uname -m)"
while read -r rel want args; do
  stem=$(basename "$rel" .rul)
  grep -q ArenaInput "$R/$rel" && continue   # arena programs need the Linux arena path (M5/M6 pending)
  if ! "$ASM" < "$R/$rel" > p.rl 2> p.err || ! "$VFY" < p.rl > p.vrl 2>> p.err || \
     ! ./a64m < p.vrl > p.macho 2>> p.err; then
    bad=$((bad+1)); echo "FAIL $rel: compile: $(head -n 1 p.err)"; continue
  fi
  if ! python3 -I "$S/check_macho.py" verify p.macho > v.out 2>&1; then
    bad=$((bad+1)); echo "FAIL $rel: $(head -n 1 v.out)"; continue
  fi
  if ! python3 -I "$S/check_macho.py" summary p.macho > s.out 2>&1 || \
     ! cmp -s s.out "$G/aarch64-macos/$stem.summary"; then
    bad=$((bad+1)); echo "FAIL $rel: structure differs from the Rust oracle"
    diff s.out "$G/aarch64-macos/$stem.summary" | head -n 8
    continue
  fi
  case "$host" in
    Darwin/arm64)
      chmod +x p.macho
      (cd "$T" && timeout 20 "$T/p.macho" < /dev/null > o 2> e); got=$?
      if [ "$got" = "$want" ] && cmp -s "$T/o" "$G/aarch64/out/$stem.stdout" && \
         cmp -s "$T/e" "$G/aarch64/out/$stem.stderr"; then
        ok=$((ok+1))
      else
        bad=$((bad+1)); echo "DIFF $rel (exit $got, golden $want)"
      fi ;;
    *) pend=$((pend+1)) ;;
  esac
  echo "structure: $rel ok"
done < "$G/aarch64/cases.txt"
if [ "$host" = Darwin/arm64 ]; then
  echo "execution: $ok same, $bad failing"
else
  echo "execution: PENDING-CI ($pend programs; host $host is not Darwin/arm64)"
fi
[ $bad -eq 0 ]
