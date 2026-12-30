#!/bin/sh
# rux/tier0/check_tier0.sh: the Tier 0 interpreter (rux/tier0/tier0.rux) against the
# stored Rust Tier 0 results (rux/golden/tier0/<name>.out and .exit, made by
# rux/golden/tier0/regen.sh from `rul run --tier0`). For every program in
# rux/tests/wp-tier0 and rux/tests/tier0 the image is assembled and verified with the
# bootstrap tools, run through the tier0 binary in an empty directory (rux/tests/tier0 holds
# programs that create files there), and its stdout and exit code are compared. A program with a
# <name>.refused golden must be refused by vfy with that line; tier0 then runs the unverified image,
# so that its own run-time check is still compared.
# Prints one line per program that differs, then the counts and the unsupported opcodes seen.
# Needs only rux/build (run rux/bootstrap.sh first).
set -eu
S=$(cd "$(dirname "$0")/.." && pwd)
B=$S/build
G=$S/golden/tier0
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
"$B/rulc" --allow-unverified "$S/tier0/tier0.rux" "$W/tier0"
"$B/rulc" --allow-unverified "$S/tier0/tier0.rux" "$W/tier0.again"
cmp -s "$W/tier0" "$W/tier0.again" || { echo "check_tier0: tier0 build is not deterministic"; exit 1; }
same=0
diff=0
traps=0
unsup=""
for dir in wp-tier0 tier0; do
  for p in "$S"/tests/$dir/*.rul; do
    [ -f "$p" ] || continue
    n=$(basename "$p" .rul)
    if [ ! -f "$G/$n.exit" ]; then
      echo "MISSING golden $n"; diff=$((diff + 1)); continue
    fi
    "$B/asm" < "$p" > "$W/p.rl"
    set +e
    "$B/vfy" < "$W/p.rl" > "$W/v.rl" 2> "$W/verr"
    v=$?
    set -e
    if [ -f "$G/$n.refused" ]; then
      if [ "$v" != 1 ] || [ "$(head -n 1 "$W/verr")" != "$(cat "$G/$n.refused")" ]; then
        diff=$((diff + 1)); echo "DIFF $dir/$n: vfy exit $v: $(head -n 1 "$W/verr")"; continue
      fi
      cp "$W/p.rl" "$W/v.rl"
    elif [ "$v" != 0 ]; then
      diff=$((diff + 1)); echo "DIFF $dir/$n: front end: $(head -n 1 "$W/verr")"; continue
    fi
    rm -rf "$W/run" && mkdir "$W/run"
    set +e
    (cd "$W/run" && "$W/tier0" - < "$W/v.rl" > "$W/out" 2> "$W/err")
    e=$?
    set -e
    if [ "$e" = 2 ]; then
      unsup="$unsup $(sed -n 's/^ERR unsupported opcode \([0-9a-f]*\) at node.*/\1/p' "$W/err")"
    fi
    # an error of the interpreter names the trap of the compiled program: its code, and its line on stderr
    # (compiled with x64 --checks; without it x86-64 code has no run-time checks)
    if [ "$e" = 1 ]; then
      "$B/x64" --checks < "$W/v.rl" > "$W/native" && chmod +x "$W/native"
      set +e
      (cd "$W/run" && "$W/native" < /dev/null > /dev/null 2> "$W/nerr")
      c=$?
      set -e
      if ! grep -q "^trap $c: " "$W/err" || [ "$(tail -n 1 "$W/err")" != "$(cat "$W/nerr")" ]; then
        diff=$((diff + 1)); echo "DIFF $dir/$n: no line of trap $c: $(tail -n 1 "$W/err")"; continue
      fi
      traps=$((traps + 1))
    fi
    if cmp -s "$W/out" "$G/$n.out" && [ "$e" = "$(cat "$G/$n.exit")" ]; then
      same=$((same + 1))
    else
      diff=$((diff + 1))
      echo "DIFF $dir/$n: exit $e (want $(cat "$G/$n.exit"))"
    fi
  done
done
echo "check_tier0: $same same, $diff different; $traps traps with their line"
list=$(printf '%s\n' $unsup | sort -u | tr '\n' ' ')
if [ -n "$list" ]; then
  echo "unsupported opcodes (hex): $list"
else
  echo "unsupported opcodes (hex): none"
fi
[ "$diff" = 0 ]
