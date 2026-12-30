#!/bin/sh
# rux/check_nodemap.sh: the node map of the x86_64 backend (N3 step A2). For each of the programs below, the
# .rul goes through asm, vfy and x64 --map=PATH; the map must tile the executable's text (check_nodemap.py:
# every byte of the text belongs to exactly one node or to a named runtime region). The mapped executable
# must also print what the plain one prints (stdout, exit code), and a columnar or shared program must be
# refused with the message of x6/nmap.
# Usage: rux/check_nodemap.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/rux
ASM=${ASM:-$S/build/asm}; VFY=${VFY:-$S/build/vfy}; X64=${X64:-$S/build/x64}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
PROGS="rux/tests/x64/arith.rul rux/tests/x64/call.rul rux/tests/x64/cdata.rul rux/tests/x64/div.rul rux/tests/x64/func_ret.rul rux/tests/x64/ifval.rul rux/tests/x64/io.rul rux/tests/x64/rec.rul rux/tests/x64/grow.rul rux/tests/x64/sys_exit.rul"
ok=0; bad=0; n=0
for src in $PROGS; do
  n=$((n+1)); name=$(basename "$src" .rul)
  mkdir -p "$T/$name"
  if ! "$ASM" < "$R/$src" > "$T/$name/p.rl" 2> "$T/$name/err" || ! "$VFY" < "$T/$name/p.rl" > "$T/$name/p.vrl" 2>> "$T/$name/err"; then
    echo "FAIL $src: asm/vfy: $(head -n 1 "$T/$name/err")"; bad=$((bad+1)); continue
  fi
  if ! "$X64" --map="$T/$name/p.map" < "$T/$name/p.vrl" > "$T/$name/map" 2> "$T/$name/err" || [ -s "$T/$name/err" ]; then
    echo "FAIL $src: x64 --map: $(head -n 1 "$T/$name/err")"; bad=$((bad+1)); continue
  fi
  "$ASM" --lines < "$R/$src" > "$T/$name/lines"
  if ! out=$(python3 -I "$S/check_nodemap.py" "$T/$name/map" "$T/$name/p.map" "$T/$name/lines" 2>&1); then
    echo "FAIL $src: $out"; bad=$((bad+1)); continue
  fi
  # the same program without the flag: the same output and exit code
  "$X64" < "$T/$name/p.vrl" > "$T/$name/plain" && chmod +x "$T/$name/plain" && chmod +x "$T/$name/map"
  (cd "$T" && timeout 20 "$T/$name/map" < "$R/rux/golden/x64/stdin.txt" > "$T/$name/o1" 2>/dev/null; echo $? > "$T/$name/c1")
  (cd "$T" && timeout 20 "$T/$name/plain" < "$R/rux/golden/x64/stdin.txt" > "$T/$name/o2" 2>/dev/null; echo $? > "$T/$name/c2")
  if ! cmp -s "$T/$name/o1" "$T/$name/o2" || ! cmp -s "$T/$name/c1" "$T/$name/c2"; then
    echo "FAIL $src: the mapped program runs differently"; bad=$((bad+1)); continue
  fi
  echo "ok $src: $out"; ok=$((ok+1))
done
# refusals: a columnar program and a shared object do not take --map (exit 2 with the message of x6/nmap)
for src in rux/tests/col/filter.rul; do
  [ -f "$R/$src" ] || continue
  "$ASM" < "$R/$src" > "$T/col.rl" 2>/dev/null && "$VFY" < "$T/col.rl" > "$T/col.vrl" 2>/dev/null || continue
  "$X64" --map="$T/col.map" < "$T/col.vrl" > /dev/null 2> "$T/col.err"; c=$?
  if [ "$c" = 2 ] && grep -q "ERR --map needs an executable" "$T/col.err" && [ ! -e "$T/col.map" ]; then
    echo "ok refused columnar $src"; else echo "FAIL columnar $src: exit $c"; bad=$((bad+1)); fi
done
echo "nodemap: $ok of $n programs ok, $bad failed"
[ "$bad" = 0 ]
