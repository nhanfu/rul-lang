#!/bin/sh
# selfhost/check_desktop_core.sh: the desktop core (examples/desktop_host/rul_core) as a shared library.
#
# Subject: examples/desktop_host/rul_core/desktop_core.rux (the Rux port of desktop_core.rul), lowered
# by rux, linked with the stdlib modules (lowered from stdlib/*.rux) and built with `rul build --shared`.
# Oracle: the original desktop_core.rul (commit f2c0d9f, the last one with it), linked and built the same way.
# The original does not link against the current stdlib without the three slab.data effect proofs
# (137..139, RUL-E078 otherwise), so the oracle is the original plus those three lines.
# Both libraries are loaded by a C harness (cc) and given the same calls: JSON commands for
# rul_core_apply_json_cmd, request bodies for rul_core_build_http_sync, HTTP responses (and one
# garbage input) for rul_core_parse_http_and_wrap_ws, plus the buffer contract cases (empty, null,
# too short, overlapping). The harness prints the status, the bits and every output buffer of each
# call; the two outputs must be the same, and the apply_json_cmd total of the first JSON must be 1750.
# Exit 0 only when the outputs are the same and no call failed to load.
# Usage: selfhost/check_desktop_core.sh
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
B=$R/selfhost/build
E=$R/examples/desktop_host/rul_core
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
cd "$T" || exit 1

fail() { echo "FAIL: $1"; exit 1; }
hex() { printf '%s' "$1" | od -An -v -tx1 | tr -d ' \n'; }

# the stdlib modules, lowered from their Rux sources
for m in slab json_tape http_client ws_frame; do
  "$B/rux" "$m.rux" < "$R/stdlib/$m.rux" > "$m.rul" 2> err.txt || fail "rux on stdlib/$m.rux: $(head -n 1 err.txt)"
done
STD="slab.rul json_tape.rul http_client.rul ws_frame.rul"

# oracle: the original .rul plus the three slab.data proofs
# the original .rul is no longer in the tree: it is read from the commit that still has it (1185 lines)
ORIG=f2c0d9f
git -C "$R" show "$ORIG:examples/desktop_host/rul_core/desktop_core.rul" > oracle.rul 2> err.txt || fail "no original desktop_core.rul at $ORIG: $(head -n 1 err.txt)"
sed -i '/^proof 136 /a proof 137 rule=func_region_effect func=2 slot=1 pre=owned post=owned\nproof 138 rule=func_region_effect func=3 slot=1 pre=owned post=owned\nproof 139 rule=func_region_effect func=4 slot=1 pre=owned post=owned' oracle.rul
"$B/rul" link --shared $STD oracle.rul -o oracle.rl > link_o.txt 2>&1 || fail "oracle link: $(head -n 1 link_o.txt)"
"$B/rul" build --shared -o liboracle.so oracle.rl > build_o.txt 2>&1 || fail "oracle build --shared: $(head -n 1 build_o.txt)"

# subject: the Rux port
[ -f "$E/desktop_core.rux" ] || fail "no port: $E/desktop_core.rux"
"$B/rux" desktop_core.rux < "$E/desktop_core.rux" > subject.rul 2> err.txt || fail "rux on desktop_core.rux: $(head -n 1 err.txt)"
"$B/rul" link --shared $STD subject.rul -o subject.rl > link_s.txt 2>&1 || fail "subject link: $(head -n 1 link_s.txt)"
"$B/rul" build --shared -o libsubject.so subject.rl > build_s.txt 2>&1 || fail "subject build --shared: $(head -n 1 build_s.txt)"

# harness: loads a library, runs the calls of stdin, prints one line per call and the output buffers.
# Buffer arguments: in:<hex> (non-null, its bytes), null:<len> (NULL pointer), out:<n> (zeroed buffer
# of n bytes), same:<len> (the pointer of the previous buffer argument, with len bytes).
# Scalar arguments: i:<int64>. Each export is called as (ptr, len, ptr, len, i64); unused registers are
# ignored by the callee. Output buffers are printed in hex after the status line.
cat > harness.c <<'C'
#include <dlfcn.h>
#include <inttypes.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
typedef struct { int32_t status; uint32_t reserved; uint64_t bits; } rul_abi_result_t;
typedef rul_abi_result_t (*fn_t)(void *, size_t, void *, size_t, int64_t);
static int unhex(const char *s, unsigned char *dst, size_t n) {
    for (size_t i = 0; i < n; i++) {
        unsigned v;
        if (sscanf(s + 2 * i, "%2x", &v) != 1) return -1;
        dst[i] = (unsigned char)v;
    }
    return 0;
}
int main(int argc, char **argv) {
    if (argc != 2) { fprintf(stderr, "usage: harness lib.so < calls\n"); return 2; }
    void *h = dlopen(argv[1], RTLD_NOW | RTLD_LOCAL);
    if (!h) { fprintf(stderr, "dlopen: %s\n", dlerror()); return 3; }
    static char line[8192];
    while (fgets(line, sizeof line, stdin)) {
        size_t L = strlen(line);
        if (L && line[L - 1] == '\n') line[--L] = '\0';
        if (!*line) continue;
        char *tok[16];
        int nt = 0;
        for (char *p = strtok(line, " "); p && nt < 16; p = strtok(NULL, " ")) tok[nt++] = p;
        const char *sym = tok[0];
        fn_t f = (fn_t)dlsym(h, sym);
        if (!f) { fprintf(stderr, "dlsym %s: %s\n", sym, dlerror()); return 5; }
        void *ptr[2] = {NULL, NULL};
        size_t len[2] = {0, 0};
        unsigned char *buf[2] = {NULL, NULL};
        size_t outlen[2] = {0, 0};
        int nb = 0, nout = 0;
        int64_t scal = 0;
        unsigned char *last = NULL;
        size_t lastlen = 0;
        for (int k = 1; k < nt; k++) {
            const char *a = tok[k];
            if (!strncmp(a, "in:", 3)) {
                size_t n = strlen(a + 3) / 2;
                unsigned char *b = calloc(n + 1, 1);
                if (unhex(a + 3, b, n)) { fprintf(stderr, "bad hex\n"); return 6; }
                if (nb >= 2) { fprintf(stderr, "too many buffers\n"); return 4; }
                ptr[nb] = b; len[nb] = n; last = b; lastlen = n; nb++;
            } else if (!strncmp(a, "null:", 5)) {
                if (nb >= 2) { fprintf(stderr, "too many buffers\n"); return 4; }
                ptr[nb] = NULL; len[nb] = (size_t)strtoul(a + 5, NULL, 10); nb++;
            } else if (!strncmp(a, "out:", 4)) {
                size_t n = (size_t)strtoul(a + 4, NULL, 10);
                unsigned char *b = calloc(n + 1, 1);
                if (nb >= 2) { fprintf(stderr, "too many buffers\n"); return 4; }
                ptr[nb] = b; len[nb] = n; buf[nout] = b; outlen[nout] = n; nout++;
                last = b; lastlen = n; nb++;
            } else if (!strncmp(a, "same:", 5)) {
                if (!last || nb >= 2) { fprintf(stderr, "same without a buffer\n"); return 4; }
                ptr[nb] = last; len[nb] = (size_t)strtoul(a + 5, NULL, 10);
                nb++;
            } else if (!strncmp(a, "i:", 2)) {
                scal = strtoll(a + 2, NULL, 10);
            } else {
                fprintf(stderr, "bad argument %s\n", a);
                return 4;
            }
        }
        if (nb == 1) { ptr[1] = NULL; len[1] = 0; }
        rul_abi_result_t r = f(ptr[0], len[0], ptr[1], len[1], scal);
        printf("%s status=%" PRId32 " reserved=%" PRIu32 " bits=%016" PRIx64, sym, r.status, r.reserved, r.bits);
        for (int o = 0; o < nout; o++) {
            printf(" out%d=", o);
            for (size_t i = 0; i < outlen[o]; i++) printf("%02x", buf[o][i]);
        }
        printf("\n");
    }
    dlclose(h);
    return 0;
}
C
cc -O0 -o harness harness.c -ldl || fail "harness build"

# the calls: one JSON command set, request bodies, HTTP responses and the buffer contract cases
J1='{"items":[{"id":1,"amount_cents":500,"priority":2},{"id":2,"amount_cents":1250,"priority":5}]}'
J2='{"items":[{"id":1,"amount_cents":500,"priority":2},{"id":2,"amount_cents":1250,"priority":5}],"delete_id":2}'
J3='{"items":[]}'
J4='{"nothing":1}'
J5='{"items":[{"id":1}]}'
J6='!!'
J7='{"items":[{"id":1,"amount_cents":7,"priority":1},{"id":2,"amount_cents":9,"priority":1},{"id":3,"amount_cents":11,"priority":4}]}'
HTTP200='HTTP/1.1 200 OK\r\nContent-Length: 5\r\n\r\nhello'
HTTP404='HTTP/1.1 404 Not Found\r\nContent-Length: 2\r\n\r\nno'
GARBAGE='xyz'
cat > calls.txt <<CALLS
rul_core_apply_json_cmd in:$(hex "$J1") out:64
rul_core_apply_json_cmd in:$(hex "$J2") out:64
rul_core_apply_json_cmd in:$(hex "$J3") out:64
rul_core_apply_json_cmd in:$(hex "$J4") out:64
rul_core_apply_json_cmd in:$(hex "$J5") out:64
rul_core_apply_json_cmd in:$(hex "$J6") out:64
rul_core_apply_json_cmd in:$(hex "$J7") out:64
rul_core_apply_json_cmd in:$(hex "$J1") out:31
rul_core_apply_json_cmd in:$(hex "$J1") out:33
rul_core_apply_json_cmd in: out:64
rul_core_apply_json_cmd null:0 out:64
rul_core_apply_json_cmd in:$(hex "$J1") same:64
rul_core_apply_json_cmd null:5 out:64
rul_core_build_http_sync in:$(hex hello) null:256 i:1
rul_core_parse_http_and_wrap_ws null:4 out:256 i:1
rul_core_build_http_sync in:$(hex hello) out:256 i:1
rul_core_build_http_sync in:$(hex hello) out:256 i:0
rul_core_build_http_sync in:$(hex hello) out:10 i:1
rul_core_build_http_sync in: out:256 i:1
rul_core_build_http_sync null:0 out:256 i:1
rul_core_build_http_sync in:$(hex "$J1") out:256 i:0
rul_core_parse_http_and_wrap_ws in:$(hex "$(printf "$HTTP200")") out:256 i:305419896
rul_core_parse_http_and_wrap_ws in:$(hex "$(printf "$HTTP404")") out:256 i:305419896
rul_core_parse_http_and_wrap_ws in:$(hex "$GARBAGE") out:256 i:1
rul_core_parse_http_and_wrap_ws in: out:256 i:1
rul_core_parse_http_and_wrap_ws null:0 out:256 i:1
rul_core_parse_http_and_wrap_ws in:$(hex "$(printf "$HTTP200")") out:8 i:1
CALLS

run_lib() { # lib calls out
  "$T/harness" "$1" < calls.txt > "$2" 2> "$2.err" || { echo "harness on $1: $(head -n 1 "$2.err")"; return 1; }
}
run_lib ./liboracle.so oracle.out || fail "oracle calls"
run_lib ./libsubject.so subject.out || fail "subject calls"
n=$(wc -l < calls.txt)
same=$(cmp -s oracle.out subject.out && echo yes || echo no)
ok0=$(grep -c ' status=0 ' oracle.out)
# the contract cases: a null pointer with bytes gives -1, an overlapping pair gives -4
contract=$(paste -d'|' calls.txt oracle.out | awk -F'|' '
  $1 ~ /null:[1-9]/ { if ($2 ~ / status=-1 /) a++; else b++ }
  $1 ~ /same:/ { if ($2 ~ / status=-4 /) c++; else d++ }
  END { print (b + d == 0 && a == 3 && c == 1) ? "yes" : "no" }')
first=$(head -n 1 oracle.out)
echo "oracle outputs: $ok0 of $n calls with status 0"
if [ "$same" = yes ] && [ "$contract" = yes ] && [ "$ok0" -ge 8 ] && echo "$first" | grep -q 'bits=00000000000006d6'; then
  echo "desktop_core: $n calls, subject == oracle"
  echo "contract cases: $contract"
  exit 0
fi
echo "desktop_core: subject and oracle differ (or the oracle sanity check fails)"
diff oracle.out subject.out | head -n 20
exit 1
