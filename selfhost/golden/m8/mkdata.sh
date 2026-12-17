#!/bin/sh
# selfhost/golden/m8/mkdata.sh DIR: writes the input files of the M8 cases into DIR/data/ (argv words data/<name>)
set -e
d=$1/data; mkdir -p "$d"
printf '\005' > "$d/n5.bin"
printf '\024' > "$d/n20.bin"
printf '\003\004' > "$d/ab34.bin"
printf 'abcdefghijklmnopqrstuvwxyz0123456789ABCD' > "$d/s40.bin"
printf 'hello\000' > "$d/z_hello.bin"
printf 'abc\000' > "$d/z_abc.bin"
