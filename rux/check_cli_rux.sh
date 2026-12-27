#!/bin/sh
# rux/check_cli_rux.sh: rux/cli.rux is the source of the `rul` command (hand maintained since the cut-over from the
# generated cli.rul, which stays in git history). It must pass `rux --check`, lower to a program that asm accepts, and the `rul`
# built from it must pass check_cli.sh (130 same, 0 different). `rulc` compiles a .rux file through rux itself.
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/rux/build
T=$(mktemp -d "${TMPDIR:-/tmp}/checkclirux.XXXXXX")
trap 'rm -rf "$T"' EXIT
"$B/rux" --check cli.rul "--lib=$R/stdlib" "--lib=$R" "--lib=$R/rux" < "$R/rux/cli.rux" > /dev/null || { echo "check_cli_rux: rux --check rejects cli.rux"; exit 1; }
"$B/rux" cli.rul "--lib=$R/stdlib" "--lib=$R" "--lib=$R/rux" < "$R/rux/cli.rux" > "$T/cli.rul" || { echo "check_cli_rux: rux failed on cli.rux"; exit 1; }
"$B/asm" < "$T/cli.rul" > "$T/cli.rl" || { echo "check_cli_rux: asm rejects the lowered cli.rux"; exit 1; }
sh "$R/rux/check_cli.sh"
