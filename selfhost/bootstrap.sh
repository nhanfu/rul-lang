#!/bin/bash
# selfhost/bootstrap.sh: build the Rul toolchain from its Rul sources, without Rust.
#
# Starts from the seed binaries in selfhost/seed (asm: .rul -> .rl, x64: .rl -> x86_64 ELF),
# builds both tools from source (stage 1), builds them again with the stage 1 tools
# (stage 2) and checks that stage 1 and stage 2 are byte for byte the same. The tools land
# in selfhost/build. `selfhost/build/rulc prog.rul out` then compiles a program.
# Usage: selfhost/bootstrap.sh [seed_dir]
set -eu
S=$(cd "$(dirname "$0")" && pwd)
SEED=${1:-$S/seed}
O=$S/build
mkdir -p "$O"
step() { # asm x64 name -> $O/name.<stage>
  "$1" < "$S/$3.rul" > "$O/$3.rl"
  "$2" < "$O/$3.rl" > "$O/$3.$4"
  chmod +x "$O/$3.$4"
}
step "$SEED/asm" "$SEED/x64" asm s1
step "$SEED/asm" "$SEED/x64" x64 s1
step "$O/asm.s1" "$O/x64.s1" asm s2
step "$O/asm.s1" "$O/x64.s1" x64 s2
for t in asm x64; do
  cmp -s "$O/$t.s1" "$O/$t.s2" || { echo "bootstrap: $t stage 1 and stage 2 differ"; exit 1; }
  mv "$O/$t.s2" "$O/$t"; rm -f "$O/$t.s1" "$O/$t.rl"
done
cat > "$O/rulc" <<'SH'
#!/bin/sh
# rulc prog.rul out: compile a Rul program to an x86_64 Linux executable (no verifier yet)
set -e
D=$(cd "$(dirname "$0")" && pwd)
T=$(mktemp)
trap 'rm -f "$T"' EXIT
"$D/asm" < "$1" > "$T"
"$D/x64" < "$T" > "$2"
chmod +x "$2"
SH
chmod +x "$O/rulc"
echo "bootstrap: ok, asm $(wc -c < "$O/asm") bytes, x64 $(wc -c < "$O/x64") bytes, stage 1 == stage 2"
