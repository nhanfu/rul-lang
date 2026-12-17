#!/bin/sh
# selfhost/golden/m8/regen.sh: regenerate the M8 runtime goldens (sockets, channels, tasks, FFI) from the Rust
# oracle target/release/rul. Each case runs the oracle build of a program with the argument list in cases.txt,
# stdin is selfhost/golden/x64/stdin.txt. Needs target/release/rul; never generated from Rul output.
set -u
G=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$G/../../.." && pwd)
RUL=${RUL:-$R/target/release/rul}
W=${GOLDEN_TMP:-$R/target/m8-golden-tmp}
rm -rf "$W" "$G/out" && mkdir -p "$W" "$G/out" || exit 1
sh "$G/mkdata.sh" "$W" || exit 1
: > "$G/cases.txt.new"
while read -r rel k args; do
  [ -n "$rel" ] || continue
  stem=${rel%.rul}; d=$W/$stem.$k; mkdir -p "$d" "$G/out/$stem"
  cp "$R/$rel" "$d/p.rul" && (cd "$d" && "$RUL" build p.rul >/dev/null 2>&1 </dev/null) || { echo "oracle build failed: $rel"; exit 1; }
  sin=$G/../x64/stdin.txt; av=""
  for a in $args; do case $a in stdin=*) sin=$W/${a#stdin=} ;; *) av="$av $a" ;; esac; done
  (cd "$W" && timeout 20 "$d/build/p" $av < "$sin" > "$G/out/$stem/$k.stdout" 2> "$G/out/$stem/$k.stderr"); rc=$?
  echo "$rel $k $rc $args" >> "$G/cases.txt.new"
done < "$G/inputs.txt"
mv "$G/cases.txt.new" "$G/cases.txt"
echo "m8: $(wc -l < "$G/cases.txt") runs"
