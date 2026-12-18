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
# .rl images for rl_path: ok.rul assembled, and golden/m7/ex_add.rl (fails verify as executable)
printf '\122\125\114\000\001\000\000\000\141\026\032\275\041\172\247\277\000\000\000\000\000\000\000\000\000\000\000\000\001\000\000\000\007\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\005\000\000\000\000\000\000\000\000\000\000\000\002\000\000\000\127\041\021\000\000\000\000\000\000\000\000\000\000\000\000\000\005\041\021\000\000\000\000\000\002\000\000\000\000\000\000\000\005\041\021\000\000\000\000\000\001\000\000\000\000\000\000\000\020\041\021\000\000\000\000\000\001\000\000\000\002\000\000\000\130\041\021\000\000\000\000\000\003\000\000\000\000\000\000\000\005\041\021\000\000\000\000\000\000\000\000\000\000\000\000\000\124\041\021\000\000\000\000\000\005\000\000\000\001\000\000\000' > "$D/ws/ok.rl"
printf '\122\125\114\000\001\001\000\000\237\161\144\227\017\143\355\244\000\000\000\000\000\000\000\000\000\000\000\000\002\000\000\000\005\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\045\000\000\000\000\000\000\000\000\000\000\000\005\000\000\000\002\000\000\000\042\000\000\000\002\000\000\000\010\000\000\000\377\377\000\000\000\000\000\000\000\000\000\000\127\041\021\000\000\000\000\000\000\000\000\000\000\000\000\000\006\041\021\000\000\000\000\000\000\000\000\000\000\000\000\000\006\041\021\000\000\000\000\000\001\000\000\000\000\000\000\000\020\041\021\000\000\000\000\000\001\000\000\000\002\000\000\000\124\041\021\000\000\000\000\000\003\000\000\000\001\000\000\000\122\114\106\130\001\000\001\000\000\000\000\000\000\000\002\001\000\000\000\000\000\000\000\000\000\000\000\000\007\000\162\165\154\137\141\144\144' > "$D/ws/verify.rl"
printf '\122\125\114\000\001\000\000\000\141\026\032\275\041\172\247\277\000\000\000\000\000\000\000\000\000\000\000\000\001\000\000\000\007\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\000\005\000\000\000\000\000\000\000\000\000\000\000\002\000\000\000\127\041\021\000\000\000\000\000\000\000\000\000\000\000\000\000\005\041\021\000\000\000\000\000\002\000\000\000\000\000\000\000\005\041\021\000\000\000\000\000\001\000\000\000\000\000\000\000\020\041\021\000\000\000\000\000\001\000\000\000\002\000\000\000\130\041\021\000\000\000\000\000\003\000\000\000\000\000\000\000\005\041\021\000\000\000\000\000\000\000\000\000\000\000\000\000\124\041\021\000\000\000\000\000\005\000\000\000\001\000\000\000' > "$D/outside.rl"
head -c 100 "$D/ws/ok.rl" > "$D/ws/trunc.rl"
printf 'not an rl file\n' > "$D/ws/magic.rl"
: > "$D/ws/empty.rl"
head -c 16777217 /dev/zero > "$D/ws/big.rl"
head -c 16777216 /dev/zero > "$D/ws/edge.rl"
mkdir -p "$D/ws/dir.rl"
mkfifo "$D/ws/fifo.rl"
cp "$D/ws/ok.rl" "$D/ws/sub/inner.rl"
cp "$D/ws/ok.rl" "$D/ws/okrl.txt"
ln -s ok.rl "$D/ws/link_ok.rl"
ln -s ../outside.rl "$D/ws/link_out.rl"
ln -s nothing.rl "$D/ws/dangling.rl"
ln -s loop2.rl "$D/ws/loop1.rl"
ln -s loop1.rl "$D/ws/loop2.rl"
