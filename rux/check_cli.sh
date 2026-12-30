#!/bin/sh
# rux/check_cli.sh: check the Rul command dispatcher (rux/cli.rux) against the Rust `rul`
# oracle in rux/golden/cli. The dispatcher is compiled from the current source with rulc
# (rux/build/rulc, from rux/bootstrap.sh), so no Rust is needed. The source must also pass `rux --check`.
# The driver runs the other selfhost tools (asm, vfy, ...) from its own directory, so it is
# compiled next to them as rux/build/rul.
# Each case in cases.txt runs in a scratch directory holding fixtures/*.rul, like regen.sh.
# A case listed in ported.txt must match the golden stdout, stderr and exit code exactly.
# Every other case must fail with an unsupported message (exit 2, nothing on stdout, a first
# stderr line starting `rul-selfhost: `: an unsupported subcommand or a part not ported), never
# succeed silently. Prints `cases: N same, M different, K unsupported`; exits 1 if M > 0.
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/rux/golden/cli
RULC=${RULC:-$R/rux/build/rulc}
T=$(mktemp -d "${TMPDIR:-/tmp}/checkcli.XXXXXX")
trap 'rm -rf "$T"' EXIT
CLI=${CLI:-$R/rux/build/rul}
CLI_SRC=${CLI_SRC:-$R/rux/cli.rux}
"$R/rux/build/rux" --check cli.rul "--lib=$R/stdlib" "--lib=$R" "--lib=$R/rux" < "$CLI_SRC" > /dev/null || { echo "check_cli: rux --check rejects $CLI_SRC"; exit 1; }
"$RULC" --allow-unverified "$CLI_SRC" "$CLI" || { echo "check_cli: rulc failed on $CLI_SRC"; exit 1; }
norm() { sed -e 's/Time=[0-9]* ns/Time=N ns/g' -e 's/"\([a-z_]*_ns\)":[0-9]*/"\1":N/g' \
  -e 's/[0-9][0-9.]* \(ns\|us\|ms\)\b/N \1/g' -e 's/[0-9][0-9.]* GB\/s/N GB\/s/g' \
  -e 's/\(verify_ns\|tier2_exec_ns\)=[0-9]*/\1=N/g' -e 's/\(bw\|reward\)=[0-9.]*/\1=N/g'; }
# The Rul backends lay out code differently from the Rust ones (their behaviour is checked by
# check_x64.sh and the other backend checks), so the size of a built executable or library is
# not compared.
bsize() { sed -e 's/) + \([^ ]*\) ([0-9]* B /) + \1 (N B /' -e 's/^\(\[RUL BUILD SHARED OK\] [^ ]* -> [^ ]*\) ([0-9]* B /\1 (N B /'; }
set -f
same=0; ndiff=0; unsup=0
while read -r name args; do
  rm -rf "$T/w"; mkdir "$T/w"; (set +f; cp "$G"/fixtures/*.rul "$T/w/")
  # huge.rl: a sparse .rl over the 16 MiB load limit (MAX_RL_FILE_BYTES)
  truncate -s 17000000 "$T/w/huge.rl"
  # huge.rul: a sparse .rul source over the same limit (read_bounded_utf8)
  truncate -s 17000000 "$T/w/huge.rul"
  set --
  for a in $args; do
    case $a in @x[0-9]*) a=$(head -c "${a#@x}" /dev/zero | tr '\0' x) ;; esac
    set -- "$@" "$a"
  done
  code=0
  (cd "$T/w" && "$CLI" "$@" > "$T/out" 2> "$T/err") || code=$?
  norm < "$T/out" | bsize > "$T/out.n"; norm < "$T/err" | bsize > "$T/err.n"
  bsize < "$G/out/$name" > "$T/gout"; bsize < "$G/err/$name" > "$T/gerr"
  if grep -qx "$name" "$G/ported.txt"; then
    want=$(awk -v n="$name" '$1 == n { print $2 }' "$G/exit.txt")
    if cmp -s "$T/out.n" "$T/gout" && cmp -s "$T/err.n" "$T/gerr" && [ "$code" = "$want" ]; then
      same=$((same+1))
    else
      ndiff=$((ndiff+1)); echo "DIFF $name: exit $code (want $want)"
      diff "$T/gout" "$T/out.n" | head -5; diff "$T/gerr" "$T/err.n" | head -5
    fi
  elif [ "$code" = 2 ] && [ ! -s "$T/out" ] && head -n 1 "$T/err" | grep -q '^rul-selfhost: '; then
    unsup=$((unsup+1))
  else
    ndiff=$((ndiff+1)); echo "DIFF $name: not ported but not the unsupported message (exit $code)"
  fi
done < "$G/cases.txt"
echo "cases: $same same, $ndiff different, $unsup unsupported"
[ "$ndiff" -eq 0 ]
