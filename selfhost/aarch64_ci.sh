#!/bin/sh
# selfhost/aarch64_ci.sh OUT: run on x86_64 (CI job x86-build). Builds the AArch64 backend with the
# x86_64 Rul chain, then compiles every program in golden/aarch64/cases.txt to an AArch64 ELF in OUT.
# The ELF files are run on an AArch64 host by selfhost/aarch64_ci_run.sh.
set -eu
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/selfhost
OUT=$1
mkdir -p "$OUT"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T"
"$S/build/rux" aarch64.rux "--lib=$R/stdlib" < "$S/aarch64.rux" | "$S/build/asm" > a64.rl
"$S/build/vfy" < a64.rl > a64.vrl
"$S/build/x64" < a64.vrl > a64
chmod +x a64
while read -r rel want args; do
  stem=$(basename "$rel" .rul)
  "$S/build/asm" < "$R/$rel" > p.rl
  "$S/build/vfy" < p.rl > p.vrl
  ./a64 < p.vrl > "$OUT/$stem.elf"
  chmod +x "$OUT/$stem.elf"
done < "$S/golden/aarch64/cases.txt"
cp "$S/golden/aarch64/cases.txt" "$OUT/cases.txt"
