#!/bin/sh
# selfhost/check_bench.sh: check the Rul rul-bench (selfhost/cli.rul built with BENCH = 1, see
# selfhost/cli/8_bench.rul) against the Rust `rul-bench` oracle in selfhost/golden/bench. The
# driver is compiled from the current source with rulc (selfhost/build/rulc, from
# selfhost/bootstrap.sh) next to the other selfhost tools as selfhost/build/rul-bench, so no Rust
# is needed. Each case in cases.txt runs in a scratch directory set up like regen.sh does.
# A case listed in ported.txt must match the golden stdout, stderr and exit code exactly (times
# and executable sizes normalized). A case listed in own.txt (the default benchmark and --fuzz,
# whose Rust output measures the Rust engine) runs with RUL_BENCH_QUICK=1 and must exit 0 with
# nothing on stderr and the port's own golden stdout (own/<name>, from own_regen.sh, normalized by
# ownnorm.sh). Every other case must fail with an unsupported message (exit 2, nothing on stdout, a
# first stderr line starting `rul-selfhost: `).
# Then the port's own pipeline runs end to end: `compile main.rul` with the Rul backend and
# `exec-aot` of that executable must print the same result as the oracle's m.exe (golden `exec`).
# Prints `cases: N same, M different, K unsupported`; exits 1 if M > 0.
R=$(cd "$(dirname "$0")/.." && pwd)
G=$R/selfhost/golden/bench
RULC=${RULC:-$R/selfhost/build/rulc}
T=$(mktemp -d "${TMPDIR:-/tmp}/checkbench.XXXXXX")
trap 'rm -rf "$T"' EXIT
BENCH=${BENCH:-$R/selfhost/build/rul-bench}
sed 's/^const BENCH = 0$/const BENCH = 1/' "$R/selfhost/cli.rul" > "$T/bench.rul"
"$RULC" "$T/bench.rul" "$BENCH" || { echo "check_bench: rulc failed on selfhost/cli.rul (BENCH = 1)"; exit 1; }
norm() { sed -e 's/[0-9][0-9]* ns/N ns/g' -e 's/Time=[0-9.]* us/Time=N us/' \
  -e 's/ELF64=[0-9]* B (MachineCode=[0-9]* B)/ELF64=N B (MachineCode=N B)/'; }
setup() {
  rm -rf "$T/w"; mkdir "$T/w"; (set +f; cp -p "$G"/fixtures/* "$T/w/")
  mkdir "$T/w/dir.rl" "$T/w/dir.rul"
  truncate -s 17000000 "$T/w/huge.rul"
}
. "$G/ownnorm.sh"
set -f
same=0; ndiff=0; unsup=0
while read -r name args; do
  setup
  set --
  for a in $args; do
    case $a in @empty) a= ;; esac
    set -- "$@" "$a"
  done
  code=0
  if grep -qx "$name" "$G/own.txt"; then
    (cd "$T/w" && RUL_BENCH_QUICK=1 "$BENCH" "$@" > "$T/out" 2> "$T/err") || code=$?
    ownnorm < "$T/out" > "$T/out.n"
    if [ "$code" = 0 ] && [ ! -s "$T/err" ] && cmp -s "$T/out.n" "$G/own/$name"; then
      same=$((same+1))
    else
      ndiff=$((ndiff+1)); echo "DIFF $name (own golden): exit $code"
      diff "$G/own/$name" "$T/out.n" | head -5; head -n 3 "$T/err"
    fi
    continue
  fi
  (cd "$T/w" && "$BENCH" "$@" > "$T/out" 2> "$T/err") || code=$?
  norm < "$T/out" > "$T/out.n"; norm < "$T/err" > "$T/err.n"
  if grep -qx "$name" "$G/ported.txt"; then
    want=$(awk -v n="$name" '$1 == n { print $2 }' "$G/exit.txt")
    if cmp -s "$T/out.n" "$G/out/$name" && cmp -s "$T/err.n" "$G/err/$name" && [ "$code" = "$want" ]; then
      same=$((same+1))
    else
      ndiff=$((ndiff+1)); echo "DIFF $name: exit $code (want $want)"
      diff "$G/out/$name" "$T/out.n" | head -5; diff "$G/err/$name" "$T/err.n" | head -5
    fi
  elif [ "$code" = 2 ] && [ ! -s "$T/out" ] && head -n 1 "$T/err" | grep -q '^rul-selfhost: '; then
    unsup=$((unsup+1))
  else
    ndiff=$((ndiff+1)); echo "DIFF $name: not ported but not the unsupported message (exit $code)"
  fi
done < "$G/cases.txt"
# the port's own compile + exec-aot
setup
code=0
(cd "$T/w" && "$BENCH" compile main.rul own.exe > /dev/null && "$BENCH" exec-aot ./own.exe arena.bin > "$T/out") || code=$?
got=$(sed -e 's/Binary=[^ ]*/Binary=B/' -e 's/Time=[0-9.]* us/Time=N us/' "$T/out")
want=$(sed -e 's/Binary=[^ ]*/Binary=B/' "$G/out/exec_arena")
if [ "$code" = 0 ] && [ "$got" = "$want" ]; then
  same=$((same+1))
else
  ndiff=$((ndiff+1)); echo "DIFF own compile + exec-aot: exit $code"; echo "  got:  $got"; echo "  want: $want"
fi
echo "cases: $same same, $ndiff different, $unsup unsupported"
[ "$ndiff" -eq 0 ]
