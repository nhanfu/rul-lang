#!/bin/sh
# mkenv.sh DIR: the environment of the rul_report_issue cases (T12, design/mcp.md): the workspace of
# tests/wp-mcp-ws/mkws.sh in DIR/d, its ws a git repository whose origin is
# https://github.com/example-org/example-app.git (target current_project), and DIR/bin/gh, the stub
# `gh` of golden/issue/gh_stub.sh. Run every case with DIR/bin first on PATH,
# RUL_GH_STUB_DIR=selfhost/golden/issue/gh and RUL_GH_STUB from NAME.gh: no case may reach a real
# `gh` (the stub never touches the network).
set -eu
S=$(cd "$(dirname "$0")/../.." && pwd)
D=$1
mkdir -p "$D/bin"
cp "$S/golden/issue/gh_stub.sh" "$D/bin/gh"
chmod +x "$D/bin/gh"
"$S/tests/wp-mcp-ws/mkws.sh" "$D/d"
( cd "$D/d/ws" && git init -q . && git remote add origin https://github.com/example-org/example-app.git )
