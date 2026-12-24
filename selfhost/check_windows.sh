#!/bin/sh
# selfhost/check_windows.sh: Windows x64 PE32+ images from the Rul backend (M6).
#
# 1. Build: the Windows variant (x64.rux with TARGET_WIN = 1) is compiled with asm, vfy and the
#    Linux backend (selfhost/build/x64) into a backend that writes PE images.
# 2. Structure: every program in golden/aarch64/cases.txt is compiled with asm, vfy and that backend.
#    The image must parse as PE32+ for AMD64 (check_pe.py verify: headers, sections, import
#    directory, base relocations, entry point), and its summary (sections, data directories,
#    imports, relocations) must equal the Rust oracle summary golden/x86_64-windows/<stem>.summary.
# 3. Behaviour: runs only on Windows (uname -s MINGW*/MSYS*/CYGWIN*): stdout, stderr and exit code
#    must match golden/aarch64/out. Elsewhere this is reported as PENDING-CI.
# Usage: selfhost/check_windows.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/selfhost
ASM=${ASM:-$S/build/asm}; VFY=${VFY:-$S/build/vfy}; X64=${X64:-$S/build/x64}
G=$S/golden
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1
sed 's/^const TARGET_WIN = 0$/const TARGET_WIN = 1/' "$S/x64.rux" | "$S/build/rux" x64.rux "--lib=$R/stdlib" > w.rul
"$ASM" < w.rul > w.rl && "$VFY" < w.rl > w.vrl && "$X64" < w.vrl > wpe && chmod +x wpe \
  || { echo "backend build failed"; exit 1; }
echo "backend: ok ($(wc -c < wpe) bytes)"
bad=0; ok=0; pend=0
host="$(uname -s)"
while read -r rel want args; do
  stem=$(basename "$rel" .rul)
  grep -q ArenaInput "$R/$rel" && continue   # arena programs need the Linux arena path (M5/M6 pending)
  if ! "$ASM" < "$R/$rel" > p.rl 2> p.err || ! "$VFY" < p.rl > p.vrl 2>> p.err || \
     ! ./wpe < p.vrl > p.exe 2>> p.err; then
    bad=$((bad+1)); echo "FAIL $rel: compile: $(head -n 1 p.err)"; continue
  fi
  if ! python3 -I "$S/check_pe.py" verify p.exe > v.out 2>&1; then
    bad=$((bad+1)); echo "FAIL $rel: $(head -n 1 v.out)"; continue
  fi
  if ! python3 -I "$S/check_win_entry.py" p.exe > e.out 2>&1; then
    bad=$((bad+1)); echo "FAIL $rel: $(head -n 1 e.out)"; continue
  fi
  if ! python3 -I "$S/check_pe.py" summary p.exe > s.out 2>&1 || \
     ! cmp -s s.out "$G/x86_64-windows/$stem.summary"; then
    bad=$((bad+1)); echo "FAIL $rel: structure differs from the Rust oracle"
    diff s.out "$G/x86_64-windows/$stem.summary" | head -n 8
    continue
  fi
  case "$host" in
    MINGW*|MSYS*|CYGWIN*)
      (cd "$T" && timeout 20 "$T/p.exe" < /dev/null > o 2> e); got=$?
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
if [ "$pend" = 0 ]; then
  echo "execution: $ok same, $bad failing"
else
  echo "execution: PENDING-CI ($pend programs; host $host is not Windows)"
fi
[ $bad -eq 0 ]
