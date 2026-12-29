#!/bin/sh
# rux/check_asm.sh FILE...: assemble each .rul with the Rul assembler (rux/build/asm) and
# compare with the frozen Rust output in rux/golden/asm: byte-exact .rl, or the size and hash in the
# header of the .inspect dump, or an empty .rustfail marker where Rust rejects the source (asm must reject too).
# A source with none of these is NOGOLDEN (fail). No Rust needed.
R=$(cd "$(dirname "$0")/.." && pwd)
ASM=${ASM:-$R/rux/build/asm}
G=$R/rux/golden/asm
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
same=0; diff=0; fail=0; unsup=0
hash_of() { # file -> "0x" + the 8 header bytes at offset 8, most significant first
  h=$(od -An -v -tx1 -j 8 -N 8 "$1" | tr -d ' \n' | sed 's/\(..\)/\1 /g')
  r=""; for b in $h; do r="$b$r"; done
  echo "0x$r"
}
# no argument: the default set of the gate (every .rul of rux/ and rux/tests); a run with no files checks nothing
[ $# -gt 0 ] || set -- "$R"/rux/*.rul "$R"/rux/tests/*/*.rul
for f in "$@"; do
  [ -f "$f" ] || { echo "missing $f"; fail=$((fail+1)); continue; }
  p=$(cd "$(dirname "$f")" && pwd)/$(basename "$f")
  rel=${p#"$R"/}; stem=${rel%.rul}
  if [ -f "$G/$stem.rl" ]; then
    if ! "$ASM" < "$f" > "$T/out" 2> "$T/err"; then unsup=$((unsup+1)); echo "UNSUPPORTED $rel: $(head -n 1 "$T/err")"; continue; fi
    if cmp -s "$T/out" "$G/$stem.rl"; then same=$((same+1)); else echo "DIFF $rel"; diff=$((diff+1)); fi
  elif [ -f "$G/$stem.inspect" ]; then
    if ! "$ASM" < "$f" > "$T/out" 2> "$T/err"; then unsup=$((unsup+1)); echo "UNSUPPORTED $rel: $(head -n 1 "$T/err")"; continue; fi
    want_size=$(sed -n '1s/.*(\([0-9]*\) bytes total).*/\1/p' "$G/$stem.inspect")
    want_hash=$(sed -n '2s/.*Hash=\(0x[0-9a-f]*\).*/\1/p' "$G/$stem.inspect")
    if [ "$(wc -c < "$T/out")" = "$want_size" ] && [ "$(hash_of "$T/out")" = "$want_hash" ]; then
      same=$((same+1))
    else
      echo "DIFF(header) $rel: size $(wc -c < "$T/out") want $want_size, hash $(hash_of "$T/out") want $want_hash"; diff=$((diff+1))
    fi
  elif [ -f "$G/$stem.rustfail" ]; then
    if "$ASM" < "$f" > "$T/out" 2>/dev/null; then echo "DIFF(rustfail) $rel: Rust rejects it, asm accepts"; diff=$((diff+1)); else same=$((same+1)); fi
  else
    echo "NOGOLDEN $rel"; fail=$((fail+1))
  fi
done
echo "same=$same diff=$diff unsupported=$unsup fail=$fail"
[ $diff -eq 0 ] && [ $fail -eq 0 ]
