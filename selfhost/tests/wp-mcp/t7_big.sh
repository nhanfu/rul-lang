#!/bin/sh
# t7_big.sh: the rul_test_differential lines over the stdin and args limits (Combined args over
# 64 KiB, stdin_utf8 over 256 KiB, stdin_hex decoding to over 256 KiB). Used by
# selfhost/golden/mcp/regen.sh and selfhost/mcp/check_mcp.sh (a script, not ~800 KB of input).
P='"rul_source": "cap STDIO\n$z = ConstI64 5\noutput $z\n"'
call() { printf '{"jsonrpc": "2.0", "id": %s, "method": "tools/call", "params": {"name": "rul_test_differential", "arguments": {%s, ' "$1" "$P"; }
call 24; printf '"args": ["'; head -c 40000 /dev/zero | tr '\0' 'x'; printf '", "'; head -c 30000 /dev/zero | tr '\0' 'y'; printf '"]}}}\n'
call 25; printf '"stdin_utf8": "'; head -c 262145 /dev/zero | tr '\0' 's'; printf '"}}}\n'
call 26; printf '"stdin_hex": "'; head -c 524290 /dev/zero | tr '\0' 'a'; printf '"}}}\n'
call 27; printf '"stdin_utf8": "'; head -c 262144 /dev/zero | tr '\0' 's'; printf '"}}}\n'
