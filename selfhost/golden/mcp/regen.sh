#!/bin/sh
# selfhost/golden/mcp/regen.sh: rebuild the MCP goldens of selfhost/mcp/check_mcp.sh from the Rust
# oracle (`rul-mcp`, stdin/stdout JSON-RPC server, src/bin/rul_mcp.rs). Every input in
# selfhost/tests/wp-mcp/*.in is run through the oracle; the oversize line comes from oversize.sh.
# Needs the Rust binary: RUL_MCP=/path/to/rul-mcp (default: <repo root>/target/release/rul-mcp).
# Only for refreshing goldens; check_mcp.sh compares without Rust.
set -u
G=$(cd "$(dirname "$0")" && pwd)
S=$(cd "$G/../.." && pwd)
RUL_MCP=${RUL_MCP:-$S/../target/release/rul-mcp}
[ -x "$RUL_MCP" ] || { echo "regen: no Rust oracle at $RUL_MCP (set RUL_MCP=)"; exit 2; }
# timings differ from run to run: the goldens hold 0 (check_mcp.sh normalizes the same way)
norm() { sed -E -e 's/(\\"(assemble|verify|lint|optimize)_ns\\":)[0-9]+/\10/g' -e 's/((ASSEMBLE|VERIFY)_NS: )[0-9]+/\10/g'; }
rm -f "$G"/*.out
for f in "$S"/tests/wp-mcp/*.in; do
  name=$(basename "$f" .in)
  "$RUL_MCP" < "$f" > "$G/$name.raw" || { echo "FAIL $name"; exit 1; }
  norm < "$G/$name.raw" > "$G/$name.out" && rm -f "$G/$name.raw"
done
"$S/tests/wp-mcp/oversize.sh" | "$RUL_MCP" > "$G/oversize.out" || { echo "FAIL oversize"; exit 1; }
echo "mcp: $(find "$G" -name '*.out' | wc -l) goldens"
