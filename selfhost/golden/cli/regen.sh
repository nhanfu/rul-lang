#!/bin/sh
# selfhost/golden/cli/regen.sh: record the Rust `rul` oracle for every case in cases.txt.
# Each case runs in a fresh scratch directory that holds a copy of every fixtures/*.rul (main.rul,
# and lib.rul + app.rul, two modules that link).
# Stdout, stderr and the exit code go to out/<name>, err/<name> and exit.txt (`<name> <code>`).
# Timing fields (`<n> ns|us|ms`, `GB/s`, `*_ns` values, `bw=`, `reward=`) are replaced by N so the goldens are
# deterministic. Usage: selfhost/golden/cli/regen.sh [path/to/rul]
set -eu
D=$(cd "$(dirname "$0")" && pwd)
R=${1:-$D/../../../target/release/rul}
T=$(mktemp -d "${TMPDIR:-/tmp}/cligold.XXXXXX")
trap 'rm -rf "$T"' EXIT
set -f
rm -rf "$D/out" "$D/err"
mkdir -p "$D/out" "$D/err"
: > "$T/exit.txt"
norm() { sed -e 's/Time=[0-9]* ns/Time=N ns/g' -e 's/"\([a-z_]*_ns\)":[0-9]*/"\1":N/g' \
  -e 's/[0-9][0-9.]* \(ns\|us\|ms\)\b/N \1/g' -e 's/[0-9][0-9.]* GB\/s/N GB\/s/g' \
  -e 's/\(verify_ns\|tier2_exec_ns\)=[0-9]*/\1=N/g' -e 's/\(bw\|reward\)=[0-9.]*/\1=N/g'; }
while read -r name args; do
  rm -rf "$T/w"; mkdir "$T/w"; (set +f; cp "$D"/fixtures/*.rul "$T/w/")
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
  (cd "$T/w" && "$R" "$@" > "$T/out" 2> "$T/err") || code=$?
  norm < "$T/out" > "$D/out/$name"
  norm < "$T/err" > "$D/err/$name"
  echo "$name $code" >> "$T/exit.txt"
done < "$D/cases.txt"
mv "$T/exit.txt" "$D/exit.txt"
echo "recorded $(wc -l < "$D/exit.txt") cases from $R"
