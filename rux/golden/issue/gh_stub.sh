#!/bin/sh
# Stub `gh` for the golden capture of `rul report-issue` (regen.sh and check_issue.sh copy it to
# bin/gh, first on PATH). It never touches the network and never forwards to a real `gh`.
# With RUL_GH_STUB unset it fails like a missing login. With RUL_GH_STUB=MODE, `gh issue SUB ...`
# replays files from RUL_GH_STUB_DIR: MODE.SUB.out (stdout), MODE.SUB.err (stderr),
# MODE.SUB.code (exit status, default 0), MODE.SUB.echo (also print the arguments and stdin to
# stderr), MODE.SUB.kill (end by SIGKILL). A mode with no file for SUB fails with status 1.
m=${RUL_GH_STUB-}
if [ -z "$m" ] || [ "$1" != issue ]; then echo "stub gh: network disabled for golden capture" >&2; exit 1; fi
f=$RUL_GH_STUB_DIR/$m.$2
if [ -f "$f.echo" ]; then
  { printf 'stub gh args:'; for a in "$@"; do printf ' <%s>' "$a"; done; printf '\nstub gh stdin:\n'; cat; } >&2
else
  cat >/dev/null
fi
found=0
[ -f "$f.out" ] && { cat "$f.out"; found=1; }
[ -f "$f.err" ] && { cat "$f.err" >&2; found=1; }
[ -f "$f.echo" ] && found=1
[ -f "$f.kill" ] && kill -9 $$
[ "$found" = 1 ] || { echo "stub gh: no data for $m $2" >&2; exit 1; }
c=0; [ -f "$f.code" ] && c=$(cat "$f.code")
exit "$c"
