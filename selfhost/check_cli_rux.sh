#!/bin/sh
# selfhost/check_cli_rux.sh: selfhost/cli.rux is the Rux form of selfhost/cli.rul (rul2rux level 1, 14.5k lines of it as
# Rux functions, the rest in `asm { }` blocks). It must be what rul2rux makes of the current cli.rul, give the same `.rl`
# bytes, pass `rux --check`, and the `rul` built from it must pass check_cli.sh (130 same, 0 different).
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/selfhost/build
T=$(mktemp -d "${TMPDIR:-/tmp}/checkclirux.XXXXXX")
trap 'rm -rf "$T"' EXIT
"$B/rul2rux" < "$R/selfhost/cli.rul" > "$T/cli.rux" || { echo "check_cli_rux: rul2rux failed"; exit 1; }
cmp -s "$T/cli.rux" "$R/selfhost/cli.rux" || { echo "check_cli_rux: selfhost/cli.rux is stale (rul2rux < cli.rul > cli.rux)"; exit 1; }
"$B/rux" --check cli.rul < "$R/selfhost/cli.rux" || { echo "check_cli_rux: rux --check rejects cli.rux"; exit 1; }
"$B/rux" cli.rul < "$R/selfhost/cli.rux" > "$T/cli.rul" || { echo "check_cli_rux: rux failed"; exit 1; }
"$B/asm" < "$R/selfhost/cli.rul" > "$T/a.rl" && "$B/asm" < "$T/cli.rul" > "$T/b.rl" && cmp -s "$T/a.rl" "$T/b.rl" || { echo "check_cli_rux: .rl bytes differ"; exit 1; }
CLI_SRC=$R/selfhost/cli.rux sh "$R/selfhost/check_cli.sh"
rc=$?
"$B/rulc" "$R/selfhost/cli.rul" "$B/rul"
exit $rc
