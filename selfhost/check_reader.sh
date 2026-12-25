#!/bin/sh
# selfhost/check_reader.sh: build the .rl reader (selfhost/rl_reader.rux) with rulc and compare its stdout
# and exit code on every image in selfhost/golden/reader/cases.txt with the frozen Rust reader output (no Rust needed).
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/selfhost
G=$S/golden
RULC=${RULC:-$S/build/rulc}
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
"$RULC" --allow-unverified "$S/rl_reader.rux" "$T/reader" || { echo "rulc failed on rl_reader.rux"; exit 1; }
same=0; diff=0
while read -r p want_rc want_sha; do
  "$T/reader" < "$G/$p" > "$T/out" 2> /dev/null; rc=$?
  sha=$(sha256sum < "$T/out" | cut -d' ' -f1)
  if [ "$rc" = "$want_rc" ] && [ "$sha" = "$want_sha" ]; then same=$((same+1))
  else echo "DIFF $p (exit $rc, golden $want_rc)"; diff=$((diff+1)); fi
done < "$G/reader/cases.txt"
echo "reader: $same same, $diff different"
[ $diff -eq 0 ]
