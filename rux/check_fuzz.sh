#!/bin/sh
# rux/check_fuzz.sh: no crash on broken input (compiler-perf-safety.md B5): mutations of the test programs through
# rux, asm, vfy, x64 and wasm; every run ends with an exit code of the tool, never a signal or a trap. A small,
# fixed number of runs with a fixed seed; for a long run: python3 -I rux/fuzz_tools.py --runs 100000 --seed N
R=$(cd "$(dirname "$0")/.." && pwd)
command -v python3 > /dev/null || { echo "check_fuzz: no python3"; exit 1; }
[ -x "$R/rux/build/asm" ] || { echo "check_fuzz: no rux/build (run rux/bootstrap.sh first)"; exit 2; }
T=$(mktemp -d) || exit 2
trap 'rm -rf "$T"' EXIT
exec python3 -I "$R/rux/fuzz_tools.py" --runs 2000 --keep "$T" --tool rux --tool asm --tool vfy --tool x64 --tool wasm
