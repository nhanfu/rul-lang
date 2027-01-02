#!/bin/sh
# examples/assemblium/check.sh: build the ported kernels (with the proof) and check them against the published test
# vectors (FIPS 180-4 examples; RFC 8439 sections 2.3.2 and 2.4.2), then on random inputs of many lengths against
# sha256sum and `openssl enc -chacha20`. Needs the tools of rux/build (sh rux/bootstrap.sh).
D=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$D/../.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
for p in sha256 chacha20; do
  "$R/rux/build/ruxc" "$D/$p.rux" "$W/$p" || { echo "FAIL $p does not build"; exit 1; }
done
pass=0
fail=0
same() { # name got want
  if [ "$2" = "$3" ]; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL $1: $2, want $3"; fi
}
sha() { "$W/sha256"; }
same "sha256 of nothing" "$(printf '' | sha)" e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855
same "sha256 of abc" "$(printf abc | sha)" ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
same "sha256 of 448 bits" "$(printf abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq | sha)" \
  248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1
same "sha256 of a million a" "$(head -c 1000000 /dev/zero | tr '\0' a | sha)" \
  cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0

unhex() { python3 -c 'import sys; sys.stdout.buffer.write(bytes.fromhex(sys.argv[1]))' "$1"; }
hex() { od -An -v -tx1 | tr -d ' \n'; }
key=000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f
# the header is key, counter (little endian), nonce
got=$({ unhex ${key}01000000000000090000004a00000000; head -c 64 /dev/zero; } | "$W/chacha20" | hex)
same "chacha20 block (RFC 8439 2.3.2)" "$got" \
  10f1e7e4d13b5915500fdd1fa32071c4c7d1f4c733c068030422aa9ac3d46c4ed2826446079faa0914c2d705d98b02a2b5129cd1de164eb9cbd083e8a2503c4e
text="Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
got=$({ unhex ${key}01000000000000000000004a00000000; printf %s "$text"; } | "$W/chacha20" | hex)
same "chacha20 encryption (RFC 8439 2.4.2)" "$got" \
  6e2e359a2568f98041ba0728dd0d6981e97e7aec1d4360c20a27afccfd9fae0bf91b65c5524733ab8f593dabcd62b3571639d624e65152ab8f530c359f0861d807ca0dbf500d6a6156a38e088a22b65e52bc514d16ccf806818ce91ab77937365af90bbf74a35be6b40b8eedf2785e42874d

iv=01000000000000000000004a00000000
for n in 1 55 56 63 64 65 119 120 127 128 129 1000 65535 65536 65537 200003; do
  head -c "$n" /dev/urandom > "$W/in"
  same "sha256 of $n random bytes" "$(sha < "$W/in")" "$(sha256sum < "$W/in" | cut -d' ' -f1)"
  { unhex $key$iv; cat "$W/in"; } | "$W/chacha20" > "$W/got"
  openssl enc -chacha20 -K $key -iv $iv -in "$W/in" -out "$W/want"
  same "chacha20 of $n random bytes" "$(cksum < "$W/got")" "$(cksum < "$W/want")"
  # the same bytes in pieces: reads that do not end on a block
  same "sha256 of $n bytes in pieces" "$( (head -c 7 "$W/in"; sleep 0.01; tail -c +8 "$W/in") | sha)" \
    "$(sha256sum < "$W/in" | cut -d' ' -f1)"
done
# the plain path of sha256: valgrind reports a CPU without the SHA instructions, so sha256_try gives 0 under it
if command -v valgrind > /dev/null; then
  plain() { valgrind -q --tool=none "$W/sha256"; }
  same "plain sha256 of abc" "$(printf abc | plain)" ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
  head -c 200003 /dev/urandom > "$W/in"
  same "plain sha256 of 200003 random bytes" "$(plain < "$W/in")" "$(sha256sum < "$W/in" | cut -d' ' -f1)"
else
  echo "SKIP the plain path of sha256: no valgrind"
fi
echo "assemblium kernels: $pass passed, $fail failed"
[ $fail -eq 0 ]
