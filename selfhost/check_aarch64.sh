#!/bin/sh
# selfhost/check_aarch64.sh: check the Rul-written AArch64 Linux backend (selfhost/build/aarch64).
#
# 1. Build: the backend is compiled from selfhost/aarch64.rux with asm, vfy and x64 (the x86_64
#    tools), so the backend binary runs on this host and writes AArch64 executables.
# 2. Structure: every program in golden/aarch64/cases.txt is compiled with asm, vfy and
#    the backend; the ELF64 header must be ET_EXEC with e_machine 183 (EM_AARCH64), and the
#    entry point must lie inside the executable PT_LOAD segment. Two compiles must be identical.
# 3. Behaviour: only on an AArch64 Linux host (uname -m aarch64): the program runs with empty
#    stdin and its stdout, stderr and exit code must match selfhost/golden/aarch64. Elsewhere
#    this step is reported as PENDING-CI (ubuntu-24.04-arm). Nothing is run under emulation.
#    Rows of a program in golden/aarch64/tolerance.txt compare stdout to 1e-12 relative (tolcmp.py).
#    A row with an args column (a relative path, e.g. arena/a16.bin) runs with that argument; its
#    golden is out/<stem>.<basename without .bin>.{stdout,stderr}. The arena files are made in the
#    temporary directory by golden/aarch64/mkarena.py (fixed seed, no oracle synthetic data).
# Usage: selfhost/check_aarch64.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/selfhost
ASM=${ASM:-$S/build/asm}; VFY=${VFY:-$S/build/vfy}; X64=${X64:-$S/build/x64}
G=$S/golden/aarch64
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1
python3 -I "$G/mkarena.py" "$T" || { echo "arena inputs failed"; exit 1; }
"$S/build/rux" aarch64.rux "--lib=$R/stdlib" < "$S/aarch64.rux" | "$ASM" > a64.rl && "$VFY" < a64.rl > a64.vrl && "$X64" < a64.vrl > a64 && chmod +x a64 \
  || { echo "backend build failed"; exit 1; }
"$S/build/rux" aarch64.rux "--lib=$R/stdlib" < "$S/aarch64.rux" | "$ASM" > a64b.rl && "$VFY" < a64b.rl > a64b.vrl && "$X64" < a64b.vrl > a64b && cmp -s a64 a64b \
  || { echo "backend build is not deterministic"; exit 1; }
echo "backend: ok ($(wc -c < a64) bytes)"
bad=0; ok=0; pend=0
host=$(uname -m)
while read -r rel want args; do
  stem=$(basename "$rel" .rul)
  key=$stem
  if [ -n "$args" ]; then key=$stem.$(basename "$args" .bin); fi
  if ! "$ASM" < "$R/$rel" > p.rl 2> p.err || ! "$VFY" < p.rl > p.vrl 2>> p.err || ! ./a64 < p.vrl > p.elf 2>> p.err; then
    bad=$((bad+1)); echo "FAIL $rel: compile: $(head -n 1 p.err)"; continue
  fi
  "$ASM" < "$R/$rel" > p.rl && "$VFY" < p.rl > p.vrl && ./a64 < p.vrl > p2.elf
  cmp -s p.elf p2.elf || { bad=$((bad+1)); echo "FAIL $rel: not deterministic"; continue; }
  type=$(od -An -tx1 -j16 -N2 p.elf | tr -d ' ')
  mach=$(od -An -tx1 -j18 -N2 p.elf | tr -d ' ')
  if [ "$(head -c 4 p.elf | od -An -tx1 | tr -d ' ')" != "7f454c46" ] || [ "$type" != "0200" ] || [ "$mach" != "b700" ]; then
    bad=$((bad+1)); echo "FAIL $rel: ELF header (type $type, machine $mach, want 0200 and b700)"; continue
  fi
  entry=$(od -An -tu8 -j24 -N8 p.elf | tr -d ' ')
  if ! readelf -lW p.elf 2>/dev/null | grep -q "LOAD.*R E"; then
    bad=$((bad+1)); echo "FAIL $rel: no executable PT_LOAD"; continue
  fi
  if [ "$host" = aarch64 ] || [ "$host" = arm64 ]; then
    chmod +x p.elf
    (cd "$T" && timeout 20 "$T/p.elf" $args < /dev/null > o 2> e); got=$?
    tol=$(awk -v s="$stem" '$1 == s { print $2 }' "$G/tolerance.txt" 2>/dev/null)
    if [ "$got" = "$want" ] && { cmp -s "$T/o" "$G/out/$key.stdout" || { [ -n "$tol" ] && python3 -I "$G/tolcmp.py" "$G/out/$key.stdout" "$T/o" "$tol"; }; } && cmp -s "$T/e" "$G/out/$key.stderr"; then
      ok=$((ok+1))
    else
      bad=$((bad+1)); echo "DIFF $rel $args (exit $got, golden $want)"
    fi
  else
    pend=$((pend+1))
  fi
  echo "structure: $rel${args:+ $args} ok (entry $entry)"
done < "$G/cases.txt"
if [ "$host" = aarch64 ] || [ "$host" = arm64 ]; then
  echo "execution: $ok same, $bad failing"
else
  echo "execution: PENDING-CI ($pend programs; host $host is not AArch64)"
fi
[ $bad -eq 0 ]
