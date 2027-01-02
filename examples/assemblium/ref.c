/* examples/assemblium/ref.c: the same two kernels in scalar C, as a yardstick for the times (bench.sh).
 * ref sha256 < file          prints the digest
 * ref chacha20 < hdr+file    the stream XOR, header as for chacha20.rux
 * ref read < file            only reads it; ref copy < file only reads and writes it: what the input and output cost
 * Built with -DASM and asm/kernels.asm, the two kernels are assemblium's own and the rest is the same. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#define ROR(x, n) (((x) >> (n)) | ((x) << (32 - (n))))
static uint32_t k[64] = {
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2};
static uint8_t buf[65664], out[65536];
static uint32_t h[8] = {0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19};

static uint32_t be32(const uint8_t *p) { uint32_t v; memcpy(&v, p, 4); return __builtin_bswap32(v); }

#define ROUND(a, b, c, d, e, f, g, h, j)                                                                \
    {                                                                                                   \
        uint32_t t = h + (ROR(e, 6) ^ ROR(e, 11) ^ ROR(e, 25)) + (((f ^ g) & e) ^ g) + k[i + j] + w[i + j]; \
        d += t;                                                                                         \
        h = t + (ROR(a, 2) ^ ROR(a, 13) ^ ROR(a, 22)) + ((a & b) | (c & (a | b)));                     \
    }

static void compress(const uint8_t *p) {
    uint32_t w[64], s[8];
    for (int i = 0; i < 16; i++) w[i] = be32(p + 4 * i);
    for (int i = 16; i < 64; i++)
        w[i] = w[i - 16] + w[i - 7] + (ROR(w[i - 15], 7) ^ ROR(w[i - 15], 18) ^ (w[i - 15] >> 3)) +
               (ROR(w[i - 2], 17) ^ ROR(w[i - 2], 19) ^ (w[i - 2] >> 10));
    memcpy(s, h, sizeof s);
    uint32_t a = s[0], b = s[1], c = s[2], d = s[3], e = s[4], f = s[5], g = s[6], hh = s[7];
    for (int i = 0; i < 64; i += 8) { /* unrolled by 8, as in sha256.rux */
        ROUND(a,b,c,d,e,f,g,hh, 0)
        ROUND(hh,a,b,c,d,e,f,g, 1)
        ROUND(g,hh,a,b,c,d,e,f, 2)
        ROUND(f,g,hh,a,b,c,d,e, 3)
        ROUND(e,f,g,hh,a,b,c,d, 4)
        ROUND(d,e,f,g,hh,a,b,c, 5)
        ROUND(c,d,e,f,g,hh,a,b, 6)
        ROUND(b,c,d,e,f,g,hh,a, 7)
    }
    s[0] = a, s[1] = b, s[2] = c, s[3] = d, s[4] = e, s[5] = f, s[6] = g, s[7] = hh;
    for (int i = 0; i < 8; i++) h[i] += s[i];
}

#ifdef ASM
void sha256_compress(uint32_t *state, const uint8_t *block64);
void chacha20_block(const void *key32, uint32_t counter, const void *nonce12, void *out64);
#define COMPRESS(p) sha256_compress(h, p)
#define BLOCK(ks) (chacha20_block(st + 4, st[12], st + 13, ks), st[12]++)
#else
#define COMPRESS(p) compress(p)
#define BLOCK(ks) block(ks)
#endif

static void sha256(void) {
    uint64_t total = 0;
    size_t have = 0;
    ssize_t n;
    while ((n = read(0, buf + have, 65536 - have)) > 0) {
        size_t end = have + n, at = 0;
        total += n;
        for (; at + 64 <= end; at += 64) COMPRESS(buf + at);
        have = end - at;
        memmove(buf, buf + at, have);
    }
    buf[have] = 0x80;
    memset(buf + have + 1, 0, 127 - have);
    size_t end = have >= 56 ? 128 : 64;
    for (int b = 0; b < 8; b++) buf[end - 8 + b] = (total * 8) >> (56 - 8 * b);
    COMPRESS(buf);
    if (end == 128) COMPRESS(buf + 64);
    for (int i = 0; i < 8; i++) printf("%08x", h[i]);
    printf("\n");
}

#define QR(a, b, c, d) \
    a += b; d = ROR(d ^ a, 16); c += d; b = ROR(b ^ c, 20); a += b; d = ROR(d ^ a, 24); c += d; b = ROR(b ^ c, 25);

static void pass(int wr) {
    ssize_t n;
    while ((n = read(0, buf, 65536)) > 0)
        if (wr && write(1, buf, n) != n) exit(1);
}

static uint32_t st[16] = {0x61707865, 0x3320646e, 0x79622d32, 0x6b206574};

static void block(uint32_t *ks) {
    uint32_t x[16];
    memcpy(x, st, sizeof x);
    for (int i = 0; i < 10; i++) {
        QR(x[0], x[4], x[8], x[12]) QR(x[1], x[5], x[9], x[13]) QR(x[2], x[6], x[10], x[14]) QR(x[3], x[7], x[11], x[15])
        QR(x[0], x[5], x[10], x[15]) QR(x[1], x[6], x[11], x[12]) QR(x[2], x[7], x[8], x[13]) QR(x[3], x[4], x[9], x[14])
    }
    for (int i = 0; i < 16; i++) ks[i] = x[i] + st[i];
    st[12]++;
}

static void chacha20(void) {
    size_t have = 0;
    ssize_t n;
    uint32_t ks[16];
    while (have < 48 && (n = read(0, buf + have, 48 - have)) > 0) have += n;
    if (have < 48) exit(3);
    memcpy(st + 4, buf, 48);
    have = 0;
    while ((n = read(0, buf + have, 65536 - have)) > 0) {
        size_t end = have + n, at = 0;
        for (; at + 64 <= end; at += 64) {
            BLOCK(ks);
            for (int j = 0; j < 16; j++) {
                uint32_t v;
                memcpy(&v, buf + at + 4 * j, 4);
                v ^= ks[j];
                memcpy(out + at + 4 * j, &v, 4);
            }
        }
        if (write(1, out, at) != (ssize_t)at) exit(1);
        have = end - at;
        memmove(buf, buf + at, have);
    }
    if (have) {
        BLOCK(ks);
        for (size_t i = 0; i < have; i++) out[i] = buf[i] ^ (ks[i >> 2] >> (8 * (i & 3)));
        if (write(1, out, have) != (ssize_t)have) exit(1);
    }
}

int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "sha256")) sha256();
    else if (argc == 2 && !strcmp(argv[1], "chacha20")) chacha20();
    else if (argc == 2 && !strcmp(argv[1], "read")) pass(0);
    else if (argc == 2 && !strcmp(argv[1], "copy")) pass(1);
    else return 2;
    return 0;
}
