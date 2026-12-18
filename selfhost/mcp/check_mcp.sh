#!/bin/sh
# selfhost/mcp/check_mcp.sh: runs the MCP server written in Rul (selfhost/mcp/mcp.rul) on the
# JSON-RPC inputs of selfhost/tests/wp-mcp and compares stdout and exit code with the Rust oracle
# goldens in selfhost/golden/mcp (the oversize line comes from tests/wp-mcp/oversize.sh).
# Covers the implemented methods only: see selfhost/design/mcp.md section 9 for what is not
# ported yet. Needs selfhost/build (selfhost/bootstrap.sh), no Rust. Exit 0 only when 0 differ.
set -u
S=$(cd "$(dirname "$0")/.." && pwd)
RULC=$S/build/rulc
G=$S/golden/mcp
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
[ -x "$RULC" ] || { echo "check_mcp: no $RULC (run selfhost/bootstrap.sh first)"; exit 2; }
"$RULC" "$S/mcp/mcp.rul" "$W/mcp" || { echo "check_mcp: mcp.rul does not compile"; exit 1; }
# the tools that check or assemble a program run the sibling `rul` driver and `asm`; the lint tool also runs `opt`
ln -s "$S/build/rul" "$W/rul"
ln -s "$S/build/asm" "$W/asm"
ln -s "$S/build/opt" "$W/opt"
# timings differ from run to run: the goldens hold 0 (see golden/mcp/regen.sh)
norm() { sed -E -e 's/(\\"(assemble|verify|lint|optimize|link)_ns\\":)[0-9]+/\10/g' -e 's/((ASSEMBLE|VERIFY|LINK)_NS: )[0-9]+/\10/g'; }

same=0
diff=0
run_case() { # name input-file
  { "$W/mcp" < "$2" 2>/dev/null; echo $? > "$W/code"; } | norm > "$W/out.txt"
  code=$(sed -n 1p "$W/code")
  if [ "$code" -eq 0 ] && cmp -s "$W/out.txt" "$G/$1.out"; then
    same=$((same + 1))
  else
    diff=$((diff + 1))
    echo "DIFF $1 (exit $code)"
  fi
}
for f in "$S"/tests/wp-mcp/*.in; do
  run_case "$(basename "$f" .in)" "$f"
done
"$S/tests/wp-mcp/oversize.sh" > "$W/oversize.in"
run_case oversize "$W/oversize.in"

# path arguments (design/mcp.md D-2): the server runs in the workspace that tests/wp-mcp-ws/mkws.sh
# builds, with RUL_MCP_WORKSPACE_ROOT from NAME.root when there is one (unset otherwise); goldens
# in golden/mcp-ws (hand_* are written by hand: the oracle blocks on them, see mcp.md D-2)
"$S/tests/wp-mcp-ws/mkws.sh" "$W/d"
# w_* write files: each runs in a fresh workspace, and what it wrote (tests/wp-mcp-ws/tree.sh)
# follows its answers in the golden
run_ws() { # name input-file
  D=$W/d
  case $1 in w_*|hand_w_*) rm -rf "$W/f"; "$S/tests/wp-mcp-ws/mkws.sh" "$W/f"; touch "$W/f/mark"; sleep 0.1; D=$W/f ;; esac
  if [ -f "${2%.in}.root" ]; then
    ( cd "$D/ws" && RUL_MCP_WORKSPACE_ROOT=$(cat "${2%.in}.root") "$W/mcp" < "$2" 2>/dev/null; echo $? > "$W/code" ) | norm > "$W/out.txt"
  else
    ( cd "$D/ws" && unset RUL_MCP_WORKSPACE_ROOT && "$W/mcp" < "$2" 2>/dev/null; echo $? > "$W/code" ) | norm > "$W/out.txt"
  fi
  [ "$D" = "$W/f" ] && "$S/tests/wp-mcp-ws/tree.sh" "$D" >> "$W/out.txt"
  code=$(sed -n 1p "$W/code")
  if [ "$code" -eq 0 ] && cmp -s "$W/out.txt" "$S/golden/mcp-ws/$1.out"; then
    same=$((same + 1))
  else
    diff=$((diff + 1))
    echo "DIFF ws/$1 (exit $code)"
  fi
}
for f in "$S"/tests/wp-mcp-ws/*.in; do
  run_ws "$(basename "$f" .in)" "$f"
done

echo "mcp: $same same, $diff different"
[ "$diff" -eq 0 ]
