#!/bin/sh
# oversize.sh: writes one JSON-RPC line longer than MAX_MCP_LINE_BYTES (1 MiB) after trimming.
# Used by selfhost/golden/mcp/regen.sh and selfhost/mcp/check_mcp.sh (kept as a script, not a
# checked-in 1 MiB file).
printf '{"jsonrpc":"2.0","id":1,"method":"ping","x":"'
head -c 1048600 /dev/zero | tr '\0' 'a'
printf '"}\n'
