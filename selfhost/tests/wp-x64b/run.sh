#!/bin/sh
# selfhost/tests/wp-x64b/run.sh FILE.rul...: compile each program with selfhost/build (asm, vfy, x64)
# and run it with the arguments in FILE.args (one line, paths relative to this directory) and
# stdin from FILE.stdin when present;
# stdout must equal FILE.out and the exit code FILE.code (both from the Rust oracle).
# Usage: env PATH=/usr/bin:/bin sh selfhost/tests/wp-x64b/run.sh selfhost/tests/wp-x64b/*.rul
# No file argument is a failure.
if [ $# -eq 0 ]; then echo "usage: run.sh FILE.rul..."; exit 2; fi
S=$(cd "$(dirname "$0")/../.." && pwd)
ASM=${ASM:-$S/build/asm}; VFY=${VFY:-$S/build/vfy}; X64=${X64:-$S/build/x64}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
same=0; diff=0; unsup=0
for f in "$@"; do
  case $f in /*) ;; *) f=$PWD/$f ;; esac
  dir=$(dirname "$f"); name=$(basename "$f" .rul)
  mkdir -p "$T/$name"
  if ! ( "$ASM" < "$f" > "$T/$name/p.rl" && "$VFY" < "$T/$name/p.rl" > "$T/$name/p.vrl" && "$X64" < "$T/$name/p.vrl" > "$T/$name/p" ) 2> "$T/$name/err"; then
    unsup=$((unsup+1)); echo "UNSUPPORTED $name: $(head -n 1 "$T/$name/err")"; continue
  fi
  chmod +x "$T/$name/p"
  args=$(cat "$dir/$name.args" 2>/dev/null)
  in=/dev/null; [ -f "$dir/$name.stdin" ] && in="$dir/$name.stdin"
  (cd "$dir" && timeout 20 "$T/$name/p" $args < "$in" > "$T/$name/out" 2> "$T/$name/serr"); got=$?
  want=$(cat "$dir/$name.code")
  if [ "$got" = "$want" ] && cmp -s "$T/$name/out" "$dir/$name.out"; then
    same=$((same+1))
  else
    diff=$((diff+1)); echo "DIFF $name (exit $got, oracle $want)"
  fi
done
echo "wp-x64b: $same same, $diff different, $unsup unsupported"
[ $diff -eq 0 ] && [ $unsup -eq 0 ]
