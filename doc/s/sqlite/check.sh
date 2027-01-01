#!/bin/sh
# Đọc thử từng file, rồi nối các file lại (bỏ các dòng use trỏ tới file .sp, vì trình kiểm chỉ đọc một file)
# và chạy trình kiểm tên và changes. Cần rux/build (bash rux/bootstrap.sh).
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../../.." && pwd)
T=$(mktemp -d) || exit 1
trap 'rm -rf "$T"' EXIT
for f in "$HERE"/*.sp; do
  python3 -B "$ROOT/doc/s/parse.py" "$f" || exit 1
done
# bốn invariant so sánh giá trị liệt kê chưa được trình kiểm nhận (NOTES.md, điểm 2)
cat "$HERE"/types.sp "$HERE"/expressions.sp "$HERE"/parsing.sp "$HERE"/schema.sp "$HERE"/paging.sp "$HERE"/trees.sp \
    "$HERE"/selects.sp "$HERE"/statements.sp "$HERE"/bytecode.sp "$HERE"/sqlite.sp |
  sed -e '/^use [a-z_]* from "[a-z_]*\.sp"$/d' -e '/^    invariant state /d' > "$T/all.sp"
RUL_LANG="$ROOT" "$ROOT/rux/build/ruxc" "$ROOT/rux/s/main.rux" "$T/sp" > "$T/build.log" 2>&1 || { cat "$T/build.log"; exit 1; }
if ! "$T/sp" < "$T/all.sp" > "$T/out" 2>&1; then
  cat "$T/out"
  n=$(sed -n 's/^line \([0-9]*\):.*/\1/p' "$T/out")
  [ -n "$n" ] && sed -n "${n}p" "$T/all.sp"
  exit 1
fi
echo "names and changes: $(cat "$T/out")"
echo "ai holes: $("$T/sp" holes < "$T/all.sp" | grep -c '"line"')"
