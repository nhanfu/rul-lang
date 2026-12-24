#!/bin/sh
# gen.sh NAME...: writes ../NAME.out, the output of NAME.zig (the same operations on the types of Zig's standard library).
# Needs Zig 0.14 (ZIG=path). The tests do not run it: the .out files are in the repository.
Z=${ZIG:-/usr/bin/zig0.14}
cd "$(dirname "$0")" || exit 1
C=$(mktemp -d)
trap 'rm -rf "$C"' EXIT
for n in "$@"; do
  { "$Z" build-exe "$n.zig" -O ReleaseSafe -femit-bin="$C/$n" --cache-dir "$C/c.$n" && "$C/$n" > "$C/$n.out" && {
    if [ -f "../$n.link" ]; then sed -i "2s/.*/Output_i64=$(cat "$C/$n.out")/" "../$n.link" && echo "wrote $n.link"
    else mv "$C/$n.out" "../$n.out" && echo "wrote $n.out"; fi; }; } &
done
wait
