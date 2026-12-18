#!/bin/sh
# selfhost/check_cli.sh: check the Rul command dispatcher (selfhost/cli.rul) against the Rust `rul`
# oracle in selfhost/golden/cli. The dispatcher is compiled from the current source with rulc
# (selfhost/build/rulc, from selfhost/bootstrap.sh), so no Rust is needed.
# The driver runs the other selfhost tools (asm, vfy, ...) from its own directory, so it is
# compiled next to them as selfhost/build/rul.
# Each case in cases.txt runs in a scratch directory holding fixtures/main.rul, like regen.sh.
# A case listed in ported.txt must match the golden stdout, stderr and exit code exactly.
# Every other case must fail with the unsupported message (exit 2, nothing on stdout), never
# succeed silently. Prints `cases: N same, M different, K unsupported`; exits 1 if M > 0.
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/selfhost/golden/cli
RULC=${RULC:-$R/selfhost/build/rulc}
T=$(mktemp -d "${TMPDIR:-/tmp}/checkcli.XXXXXX")
trap 'rm -rf "$T"' EXIT
CLI=${CLI:-$R/selfhost/build/rul}
"$RULC" "$R/selfhost/cli.rul" "$CLI" || { echo "check_cli: rulc failed on selfhost/cli.rul"; exit 1; }
norm() { sed -e 's/Time=[0-9]* ns/Time=N ns/g' -e 's/"\([a-z_]*_ns\)":[0-9]*/"\1":N/g' \
  -e 's/[0-9][0-9.]* \(ns\|us\|ms\)\b/N \1/g' -e 's/[0-9][0-9.]* GB\/s/N GB\/s/g' \
  -e 's/\(verify_ns\|tier2_exec_ns\)=[0-9]*/\1=N/g' -e 's/\(bw\|reward\)=[0-9.]*/\1=N/g'; }
set -f
same=0; ndiff=0; unsup=0
while read -r name args; do
  rm -rf "$T/w"; mkdir "$T/w"; cp "$G/fixtures/main.rul" "$T/w/main.rul"
  set --
  for a in $args; do
    case $a in @x[0-9]*) a=$(head -c "${a#@x}" /dev/zero | tr '\0' x) ;; esac
    set -- "$@" "$a"
  done
  code=0
  (cd "$T/w" && "$CLI" "$@" > "$T/out" 2> "$T/err") || code=$?
  norm < "$T/out" > "$T/out.n"; norm < "$T/err" > "$T/err.n"
  if grep -qx "$name" "$G/ported.txt"; then
    want=$(awk -v n="$name" '$1 == n { print $2 }' "$G/exit.txt")
    if cmp -s "$T/out.n" "$G/out/$name" && cmp -s "$T/err.n" "$G/err/$name" && [ "$code" = "$want" ]; then
      same=$((same+1))
    else
      ndiff=$((ndiff+1)); echo "DIFF $name: exit $code (want $want)"
      diff "$G/out/$name" "$T/out.n" | head -5; diff "$G/err/$name" "$T/err.n" | head -5
    fi
  elif [ "$code" = 2 ] && [ ! -s "$T/out" ] && head -n 1 "$T/err" | grep -q '^rul-selfhost: unsupported subcommand `'; then
    unsup=$((unsup+1))
  else
    ndiff=$((ndiff+1)); echo "DIFF $name: not ported but not the unsupported message (exit $code)"
  fi
done < "$G/cases.txt"
echo "cases: $same same, $ndiff different, $unsup unsupported"
[ "$ndiff" -eq 0 ]
