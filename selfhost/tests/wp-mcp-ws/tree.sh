#!/bin/sh
# tests/wp-mcp-ws/tree.sh DIR: lists what the w_* requests wrote under DIR/ws (the workspace that
# mkws.sh built in DIR): every file and directory newer than DIR/mark (the callers wait 0.1 s after
# touching it, so a write in the same clock tick is not missed), with a hash of each file,
# so check_mcp.sh can compare the written files and not only the answers
set -u
cd "$1/ws" || exit 1
echo "-- written"
find . -newer "$1/mark" \( -type f -o -type d \) | LC_ALL=C sort | while read -r f; do
  if [ -f "$f" ]; then echo "$f $(sha1sum < "$f" | cut -c1-16)"; else echo "$f/"; fi
done
