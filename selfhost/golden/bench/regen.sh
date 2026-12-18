#!/bin/sh
# selfhost/golden/bench/regen.sh: record the Rust `rul-bench` oracle for every case in cases.txt.
# Each case runs in a fresh scratch directory that holds a copy of every file in fixtures/ (the
# .rul programs, m.rl and m.exe as the Rust rul-bench packs and compiles main.rul, small scripts
# that stand in for a compiled program in `exec-aot`, and their 8-byte outputs), the directories
# dir.rl and dir.rul, and huge.rul, a sparse source over 16 MiB (the Rust rul-bench reads its first
# 16 MiB; the port does not, so no case uses it in a ported command).
# Stdout, stderr and the exit code go to out/<name>, err/<name> and exit.txt (`<name> <code>`).
# Times (`<n> ns`, `Time=<t> us`) and the sizes of a compiled executable are replaced by N so the
# goldens are deterministic. An argument `@empty` is the empty string. The cases in own.txt (the
# default benchmark and --fuzz) are recorded too, but check_bench.sh compares the port with its own
# goldens there (own_regen.sh), as their Rust output measures the Rust engine.
# Usage: selfhost/golden/bench/regen.sh [path/to/rul-bench]
set -eu
D=$(cd "$(dirname "$0")" && pwd)
R=${1:-$D/../../../target/release/rul-bench}
T=$(mktemp -d "${TMPDIR:-/tmp}/benchgold.XXXXXX")
trap 'rm -rf "$T"' EXIT
set -f
rm -rf "$D/out" "$D/err"
mkdir -p "$D/out" "$D/err"
: > "$T/exit.txt"
norm() { sed -e 's/[0-9][0-9]* ns/N ns/g' -e 's/Time=[0-9.]* us/Time=N us/' \
  -e 's/ELF64=[0-9]* B (MachineCode=[0-9]* B)/ELF64=N B (MachineCode=N B)/'; }
while read -r name args; do
  rm -rf "$T/w"; mkdir "$T/w"; (set +f; cp -p "$D"/fixtures/* "$T/w/")
  mkdir "$T/w/dir.rl" "$T/w/dir.rul"
  truncate -s 17000000 "$T/w/huge.rul"
  set --
  for a in $args; do
    case $a in @empty) a= ;; esac
    set -- "$@" "$a"
  done
  code=0
  (cd "$T/w" && "$R" "$@" > "$T/out" 2> "$T/err") || code=$?
  norm < "$T/out" > "$D/out/$name"
  norm < "$T/err" > "$D/err/$name"
  echo "$name $code" >> "$T/exit.txt"
done < "$D/cases.txt"
mv "$T/exit.txt" "$D/exit.txt"
echo "recorded $(wc -l < "$D/exit.txt") cases from $R"
