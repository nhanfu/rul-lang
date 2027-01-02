#!/bin/sh
# examples/assemblium/bench.sh [MiB] [runs]: time the Rux kernels on one file of random bytes, next to ref.c (gcc -O2),
# assemblium's own two kernels (asm/kernels.asm in the same program as ref.c), and OpenSSL, which is hand-written assembly: once as it is (it uses the SHA and vector instructions of the CPU when it
# has them) and once with OPENSSL_ia32cap=0:0, which keeps it to scalar instructions.
# Prints the median wall time in ms. Needs rux/build, gcc, nasm, openssl.
D=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$D/../.." && pwd)
MIB=${1:-256}
RUNS=${2:-7}
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
for p in sha256 chacha20; do
  "$R/rux/build/ruxc" "$D/$p.rux" "$W/$p" || exit 1
done
gcc -O2 "$D/ref.c" -o "$W/ref" || exit 1
nasm -f elf64 "$D/asm/kernels.asm" -o "$W/kernels.o" && gcc -O2 -DASM "$D/ref.c" "$W/kernels.o" -o "$W/theirs" || exit 1
# the same program without sha256_try: the times of a CPU without the SHA instructions
sed 's/if sha256_try(h, buf, at) == 1 {/if at < 0 {/' "$D/sha256.rux" > "$W/plain.rux"
"$R/rux/build/ruxc" "$W/plain.rux" "$W/plain" || exit 1
key=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f
iv=01000000000000000000004a00000000
head -c $((MIB * 1048576)) /dev/urandom > "$W/data"
{ python3 -c 'import sys; sys.stdout.buffer.write(bytes.fromhex(sys.argv[1]))' $key$iv; cat "$W/data"; } > "$W/cc"
t() { # name input command...
  name=$1
  input=$2
  shift 2
  i=0
  : > "$W/times"
  while [ $i -lt "$RUNS" ]; do
    a=$(date +%s%N)
    "$@" < "$input" > /dev/null || exit 1
    b=$(date +%s%N)
    echo $(((b - a) / 1000000)) >> "$W/times"
    i=$((i + 1))
  done
  printf '%-20s %6s ms\n' "$name" "$(sort -n "$W/times" | sed -n "$((RUNS / 2 + 1))p")"
}
"$W/sha256" < "$W/data" > "$W/a" && "$W/ref" sha256 < "$W/data" > "$W/b" && cmp -s "$W/a" "$W/b" || { echo "sha256 differs"; exit 1; }
"$W/chacha20" < "$W/cc" > "$W/a" && "$W/ref" chacha20 < "$W/cc" > "$W/b" && cmp -s "$W/a" "$W/b" || { echo "chacha20 differs"; exit 1; }
"$W/theirs" sha256 < "$W/data" > "$W/a" && "$W/ref" sha256 < "$W/data" > "$W/b" && cmp -s "$W/a" "$W/b" || { echo "sha256_compress differs"; exit 1; }
"$W/theirs" chacha20 < "$W/cc" > "$W/a" && "$W/ref" chacha20 < "$W/cc" > "$W/b" && cmp -s "$W/a" "$W/b" || { echo "chacha20_block differs"; exit 1; }
echo "$MIB MiB, median of $RUNS runs"
t "read only" "$W/data" "$W/ref" read
t "read and write" "$W/data" "$W/ref" copy
t "sha256 rux" "$W/data" "$W/sha256"
t "sha256 rux plain" "$W/data" "$W/plain"
t "sha256 assemblium" "$W/data" "$W/theirs" sha256
t "sha256 c -O2" "$W/data" "$W/ref" sha256
t "sha256 openssl" "$W/data" openssl dgst -sha256
t "sha256 scalar asm" "$W/data" env OPENSSL_ia32cap=0:0 openssl dgst -sha256
t "chacha20 rux" "$W/cc" "$W/chacha20"
t "chacha20 assemblium" "$W/cc" "$W/theirs" chacha20
t "chacha20 c -O2" "$W/cc" "$W/ref" chacha20
t "chacha20 openssl" "$W/data" openssl enc -chacha20 -K $key -iv $iv
t "chacha20 scalar asm" "$W/data" env OPENSSL_ia32cap=0:0 openssl enc -chacha20 -K $key -iv $iv
