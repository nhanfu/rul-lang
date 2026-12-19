#!/bin/sh
# selfhost/golden/mkarena.sh DIR: writes the f64 arena inputs of the x64 cases into DIR/arena/ (a8.bin, a16.bin, a8M.bin).
set -e
d=$1/arena; mkdir -p "$d"
p150='\000\000\000\000\000\300\142\100'
p25='\000\000\000\000\000\000\004\100'
printf "$p150$p150$p150$p150$p25$p25$p25$p25" > "$d/block.tmp"
cp "$d/block.tmp" "$d/a8.bin"
cat "$d/block.tmp" "$d/block.tmp" > "$d/a16.bin"
cp "$d/block.tmp" "$d/a8M.bin"
i=0; while [ $i -lt 20 ]; do cat "$d/a8M.bin" "$d/a8M.bin" > "$d/t.tmp" && mv "$d/t.tmp" "$d/a8M.bin"; i=$((i + 1)); done
rm -f "$d/block.tmp"
# the columnar tests read their data files (selfhost/tests/col/d*) from col/ (argv[1] is col/<name>)
mkdir -p "$1/col" && cp "$(dirname "$0")/../tests/col"/d* "$1/col/"
