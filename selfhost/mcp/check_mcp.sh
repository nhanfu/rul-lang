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

same=0
diff=0
run_case() { # name input-file
  "$W/mcp" < "$2" > "$W/out.txt" 2>/dev/null
  code=$?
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

# Known gap (not compared with goldens): requests with a backslash escape in a string that the Rul
# server does not decode yet (selfhost/design/mcp.md section 9, step 3). They must be refused:
# exit 4 and exactly one ERR line on stdout, never a wrong response.
gap=0
gap_bad=0
ERR='ERR unsupported request: not ported to Rul yet (see selfhost/design/mcp.md section 9)'
for f in "$S"/tests/wp-mcp-gap/*.in; do
  gap=$((gap + 1))
  "$W/mcp" < "$f" > "$W/gap.txt" 2>/dev/null
  code=$?
  if [ "$code" -ne 4 ] || [ "$(cat "$W/gap.txt")" != "$ERR" ]; then
    gap_bad=$((gap_bad + 1))
    echo "GAP-BAD $(basename "$f" .in) (exit $code)"
  fi
done
echo "mcp: $same same, $diff different"
echo "mcp gap: $gap refused as designed, $gap_bad not refused"
[ "$diff" -eq 0 ] && [ "$gap_bad" -eq 0 ]
