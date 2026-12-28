#!/bin/sh
# gen.sh NAME...: writes the output of NAME.zig (the same operations on the types of Zig's standard library) as the expected
# output of the test ../NAME.rux: the `stdout` section of its `# case` block, or its `link-output` key when the case has
# `link` (doc/design/rux-test.md, section 6).
# Needs Zig 0.14 (ZIG=path). The tests do not run it: the expected outputs are in the repository.
Z=${ZIG:-/usr/bin/zig0.14}
cd "$(dirname "$0")" || exit 1
C=$(mktemp -d)
trap 'rm -rf "$C"' EXIT
for n in "$@"; do
  { "$Z" build-exe "$n.zig" -O ReleaseSafe -femit-bin="$C/$n" --cache-dir "$C/c.$n" && "$C/$n" > "$C/$n.out" && {
    if grep -q '^# link: ' "../$n.rux"; then sed -i "s/^# link-output: .*/# link-output: Output_i64=$(cat "$C/$n.out")/" "../$n.rux" && echo "wrote the link-output of $n.rux"
    else sh ../../case_set.sh "../$n.rux" stdout < "$C/$n.out" && echo "wrote the stdout of $n.rux"; fi; }; } &
done
wait
