#!/bin/bash
# selfhost/check_shared.sh: shared libraries built by the Rul toolchain (rul link --shared, rul build --shared
# --header), loaded by C hosts. The programs and hosts are the native host suites of the Rust tests
# (src/v11_rlfx_shared_lib_tests.rs), kept in selfhost/tests/shared:
#   host_lib.rul + stdlib/vec: host_dlopen.c (dlopen: scalar, buffer, columnar SIMD, stdlib/vec and FFI calls,
#     the ABI argument errors -1..-4, traps 70..75, a call after the traps, no mapping leak over 200 calls)
#     and host_link.c (linked with -l, rpath)
#   safety_lib.rul: host_safety.c (descriptors closed when an export returns or traps, caller buffers refused
#     by RegionMove and region channels, channels empty in every call, SysArgc/SysArgv in a library, trap 76)
#   cap_none_lib.rul and the first library: host_dlclose.c (8 threads per cycle, dlopen/dlclose 5 times, no
#     mapping left after dlclose)
#   cap_none_lib.rul, the first library and overflow_lib.rul: host_mt.c (16 threads on every export with traps,
#     72 calls at once, more than the 64 pooled contexts, all reclaimed by dlclose; the throughput of 16 threads
#     against 1 is printed, and checked only with RUL_SHARED_REQUIRE_SCALING=1)
# The hosts are the Rust test's C sources with three changes: sin(1.0) is computed by the host (Rust took the
# bits from Tier 0), host threads get 1 MiB stacks and host_dlclose.c runs one wave of idle threads before its
# baseline (glibc keeps finished threads' stacks, which /proc/self/maps would count as leaks), and the
# scaling check of host_mt.c is optional (see above).
# Needs cc. Prints one line per suite (`ok` or the host's output), then `shared: N ok, M failed`; exit 1 on a failure.
S=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$S/.." && pwd)
B="${SELFHOST_BUILD:-$S/build}"
T="$S/tests/shared"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
ok=0; bad=0
pass() { ok=$((ok + 1)); echo "ok   $1"; }
fail() { bad=$((bad + 1)); echo "FAIL $1"; sed 's/^/     /' "$2" | head -20; }

# suite 1: the comprehensive library (host_lib.rul linked with stdlib/vec)
d="$W/lib"; mkdir -p "$d"
if "$B/rul" link --shared --cap "FFI|DIVERGE" "$R/stdlib/vec.rul" "$T/host_lib.rul" -o "$d/lib.rl" > "$d/log" 2>&1 &&
   "$B/rul" build --shared --header "$d/rul_v11_test.h" "$d/lib.rl" -o "$d/librul_v11_test.so" >> "$d/log" 2>&1; then
  if cc -O2 -Wall -Wextra -I "$d" "$T/host_dlopen.c" -o "$d/host_dlopen" -ldl -lm >> "$d/log" 2>&1 &&
     "$d/host_dlopen" "$d/librul_v11_test.so" >> "$d/log" 2>&1; then pass "host_dlopen"; else fail "host_dlopen" "$d/log"; fi
  if cc -O2 -Wall -Wextra -I "$d" "$T/host_link.c" -L "$d" -lrul_v11_test "-Wl,-rpath,$d" -o "$d/host_link" >> "$d/log" 2>&1 &&
     "$d/host_link" >> "$d/log" 2>&1; then pass "host_link"; else fail "host_link" "$d/log"; fi
else
  fail "host_lib build" "$d/log"
fi

# suite 2: the safety library
d="$W/safety"; mkdir -p "$d"
if "$B/rul" build --shared --header "$d/rul_v11_safety.h" "$T/safety_lib.rul" -o "$d/libsafety.so" > "$d/log" 2>&1 &&
   cc -O2 -Wall -Wextra -Werror -I "$d" "$T/host_safety.c" -o "$d/host_safety" -ldl >> "$d/log" 2>&1 &&
   "$d/host_safety" "$d/libsafety.so" >> "$d/log" 2>&1; then pass "host_safety"; else fail "host_safety" "$d/log"; fi

# suites 3 and 4: the context pool (threads, dlclose)
d="$W/pool"; mkdir -p "$d"
if "$B/rul" build --shared --header "$d/cap_none_pool.h" "$T/cap_none_lib.rul" -o "$d/libcap.so" > "$d/log" 2>&1 &&
   cp "$d/cap_none_pool.h" "$d/cap_none_mt.h" &&
   "$B/rul" build --shared "$T/overflow_lib.rul" -o "$d/libov.so" >> "$d/log" 2>&1 &&
   [ -f "$W/lib/librul_v11_test.so" ]; then
  if cc -O2 -Wall -Wextra -Werror -pthread -I "$d" "$T/host_dlclose.c" -o "$d/host_dlclose" -ldl -lm >> "$d/log" 2>&1 &&
     timeout 300 "$d/host_dlclose" "$d/libcap.so" "$W/lib/librul_v11_test.so" >> "$d/log" 2>&1; then
    pass "host_dlclose"; else fail "host_dlclose" "$d/log"; fi
  if cc -O2 -Wall -Wextra -Werror -pthread -I "$d" "$T/host_mt.c" -o "$d/host_mt" -ldl -lm >> "$d/log" 2>&1 &&
     timeout 600 "$d/host_mt" "$d/libcap.so" "$W/lib/librul_v11_test.so" "$d/libov.so" > "$d/out" 2>> "$d/log"; then
    pass "host_mt: $(grep SCALING_OK "$d/out")"; else cat "$d/out" >> "$d/log"; fail "host_mt" "$d/log"; fi
else
  fail "pool libraries build" "$d/log"
fi

# a shared library never ends the host process: SysExit is refused (the Rust message)
d="$W/exit"; mkdir -p "$d"
cat > "$d/exit.rul" <<'RUL'
cap STDIO
c_export 0 func=0 sym="bad_exit" params=void ret=i64
proof 1 rule=func_sig target=0 lo=0 hi=0 witness=i64
proof 2 rule=func_region_effect func=0 slot=none pre=owned post=owned
node $f0 = Func i64x1 a=0 b=0
node $z = ConstI64 i64x1 const_i64=0
node $ex = SysExit i64x1 a=$z b=0
node $e0 = End i64x1 a=$z b=1
output $f0
RUL
"$B/rul" build --shared "$d/exit.rul" -o "$d/exit.so" > "$d/log" 2>&1; rc=$?
if [ "$rc" = 1 ] && [ ! -e "$d/exit.so" ] &&
   grep -qx 'Error: unsupported AOT graph: Opcode::SysExit is forbidden in ET_DYN shared libraries (must never terminate host process)' "$d/log"; then
  pass "SysExit refused"; else echo "rc=$rc" >> "$d/log"; fail "SysExit refused" "$d/log"; fi

echo "shared: $ok ok, $bad failed"
[ "$bad" = 0 ]
