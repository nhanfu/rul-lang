#!/bin/sh
# mkws.sh DIR: builds the workspace that the ws_*.in requests read (rul_path and the other path
# arguments, design/mcp.md D-2). The requests use relative paths only, and the server runs with
# DIR/ws as its current directory, so answers do not depend on where DIR is. Kept as a script:
# a FIFO, a 16 MiB file and symlinks out of the tree do not belong in the repository.
set -eu
D=$1
mkdir -p "$D/ws/sub" "$D/ws/dir.rul"
P='cap NONE
proof 1 rule=func_sig target=0 lo=0 hi=0 witness=i64
$f = Func i64x1 a=0 b=0
$a = Add 2 1
Return $a
End 0
output $f
'
printf '%s' "$P" > "$D/ws/ok.rul"
printf '%s' "$P" > "$D/ws/sub/inner.rul"
printf '%s' "$P" > "$D/ws/UPPER.RUL"
printf '%s' "$P" > "$D/outside.rul"
printf 'cap NONE\n$f = Func i64x1 a=0 b=0\nReturn $nope\nEnd 0\noutput $f\n' > "$D/ws/bad.rul"
printf 'notes\n' > "$D/ws/notes.txt"
printf 'cap NONE # caf\303\251 \342\202\254\n' > "$D/ws/utf8ok.rul"
printf 'cap NONE\n\377\n' > "$D/ws/latin.rul"
printf 'cap NONE\n\342\202' > "$D/ws/trunc.rul"
printf 'ab\355\240\200cd' > "$D/ws/surrogate.rul"
printf 'abc\360\220\200' > "$D/ws/short4.rul"
printf 'x\300\200' > "$D/ws/overlong.rul"
: > "$D/ws/empty.rul"
head -c 16777217 /dev/zero > "$D/ws/big.rul"
head -c 16777216 /dev/zero | tr '\0' ' ' > "$D/ws/edge.rul"
mkfifo "$D/ws/fifo.rul"
ln -s ok.rul "$D/ws/link_ok.rul"
ln -s ../outside.rul "$D/ws/link_out.rul"
ln -s notes.txt "$D/ws/link_txt.rul"
ln -s sub "$D/ws/link_dir.rul"
ln -s nothing.rul "$D/ws/dangling.rul"
ln -s loop2.rul "$D/ws/loop1.rul"
ln -s loop1.rul "$D/ws/loop2.rul"
