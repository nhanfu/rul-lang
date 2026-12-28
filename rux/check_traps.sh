#!/bin/sh
# rux/check_traps.sh: a trap says on stderr which one it is, `trap NN: ...`, on every target (crash-proof-plan.md P3).
#   runtime   traps inside the runtime routines of rux/rt/sys.S (71, 75), in main and in a worker
#   memory    the system refuses the memory of the start: `ulimit -v` too small for the stack, the first or the second region;
#             and of a receive: `res_recv` gives Err(ENOMEM)
#   shared    a worker of a library that traps ends the process with the line; a trap in an export stays a status, silent
#   windows   the PE images of the Windows backend, run by tests/traps/peload.c (not Windows; check_windows.sh is for that)
#   aarch64   the ELF images of the AArch64 backend, run by tests/traps/a64emu.py (not an AArch64 machine)
# For the last two: exit code, stdout and stderr equal those of the x86_64 Linux image of the same program. The wasm and
# tier0 lines are checked by wasm/check_wasm.sh and tier0/check_tier0.sh. First, the runtime bytes are those of sys.S.
# Usage: rux/check_traps.sh   (x86_64 Linux; needs cc, as, python3)
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/rux; B=$S/build; D=$S/tests/traps
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0
ok() { pass=$((pass+1)); }
bad() { fail=$((fail+1)); echo "FAIL $1"; }
line() { grep "^K_TRAP$1 = " "$S/x6/base.rux" | sed 's/^[^"]*"//; s/\\x0a"$//'; }
if python3 -I "$S/rt/blob.py" --check > "$W/o" 2>&1; then ok; else bad "runtime bytes: $(cat "$W/o")"; fi

for t in t75_deadlock t71_read_range t71_task_range; do
  c=${t%%_*}; c=${c#t}
  "$B/rulc" --dev "$D/$t.rux" "$W/exe" 2> "$W/e" || { bad "$t: not built: $(head -n 1 "$W/e")"; continue; }
  timeout 10 "$W/exe" < /dev/null > "$W/o" 2> "$W/e"; got=$?
  if [ $got = "$c" ] && [ "$(cat "$W/e")" = "$(line "$c")" ]; then ok; else bad "$t: exit $got: $(head -n 1 "$W/e")"; fi
done

# 64 MiB of stack and two regions of 8 MiB, limits in KiB; without a limit the program ends with 7
if "$B/rulc" "$D/t74_memory.rux" "$W/exe" 2> "$W/e"; then
  "$W/exe" 2> "$W/e"; got=$?
  if [ $got = 7 ] && [ ! -s "$W/e" ]; then ok; else bad "t74_memory without a limit: exit $got"; fi
  for v in 60000 70000 78000; do
    (ulimit -v $v; exec "$W/exe") 2> "$W/e"; got=$?
    if [ $got = 74 ] && [ "$(cat "$W/e")" = "$(line 74)" ]; then ok; else bad "t74_memory, $v KiB: exit $got: $(head -n 1 "$W/e")"; fi
  done
else bad "t74_memory: not built: $(head -n 1 "$W/e")"; fi
# a receive of a region that needs 8 MiB more: Err(ENOMEM), and the item is still in the channel (19); without a limit 31
if "$B/rulc" "$D/enomem_recv.rux" "$W/exe" 2> "$W/e"; then
  for v in unlimited 92000 96000; do
    want=19; [ $v = unlimited ] && want=31
    (ulimit -v $v; exec "$W/exe") 2> "$W/e"; got=$?
    if [ $got = $want ] && [ ! -s "$W/e" ]; then ok; else bad "enomem_recv, $v KiB: exit $got: $(head -n 1 "$W/e")"; fi
  done
else bad "enomem_recv: not built: $(head -n 1 "$W/e")"; fi

if cc -O0 -o "$W/harness" "$S/tests/shared/harness.c" -ldl && "$B/rulc" --shared --allow-unverified "$S/tests/shared/task_join.rux" "$W/t.so" 2> /dev/null; then
  printf 'rul_direct 9\n' | timeout 10 "$W/harness" "$W/t.so" > "$W/o" 2> "$W/e"; got=$?
  if [ $got = 0 ] && grep -q 'status=71' "$W/o" && [ ! -s "$W/e" ]; then ok; else bad "shared, a trap in an export: exit $got: $(head -n 1 "$W/e")"; fi
  printf 'rul_task 9\n' | timeout 10 "$W/harness" "$W/t.so" > "$W/o" 2> "$W/e"; got=$?
  if [ $got = 71 ] && [ "$(cat "$W/e")" = "$(line 71)" ]; then ok; else bad "shared, a trap in a worker: exit $got: $(head -n 1 "$W/e")"; fi
else bad "shared: not built"; fi

backend() { # NAME SOURCE SED: a backend built from its source
  sed "$3" "$S/$2" | "$B/rux" "$2" "--lib=$R/stdlib" "--lib=$S" 2> /dev/null | "$B/asm" > "$W/b.rl" && "$B/vfy" < "$W/b.rl" > "$W/b.vrl" && "$B/x64" < "$W/b.vrl" > "$W/$1" && chmod +x "$W/$1"
}
same() { # NAME PROGRAM RUNNER...: the image of $W/NAME gives the results of the Linux one
  k=$1; p=$2; shift 2
  "$B/asm" < "$R/$p" 2> "$W/e" > "$W/p.rl" && { "$B/vfy" < "$W/p.rl" > "$W/p.vrl" 2> /dev/null || cp "$W/p.rl" "$W/p.vrl"; }
  "$B/x64" < "$W/p.vrl" > "$W/n" && chmod +x "$W/n"
  "$W/n" < /dev/null > "$W/no" 2> "$W/ne"; want=$?
  if ! "$W/$k" < "$W/p.vrl" > "$W/img" 2> "$W/e"; then bad "$k $p: $(head -n 1 "$W/e")"; return; fi
  "$@" "$W/img" < /dev/null > "$W/o" 2> "$W/e"; got=$?
  if [ $got = $want ] && cmp -s "$W/o" "$W/no" && cmp -s "$W/e" "$W/ne"; then ok; else bad "$k $p: exit $got, want $want: $(head -n 1 "$W/e")"; fi
}
M="rux/tests/m4-a64/divzero.rul rux/tests/m4-a64/minone.rul rux/tests/m4-a64/minone_rem.rul rux/tests/m4-a64/divrem.rul
rux/tests/wp-arm/const42.rul rux/tests/wp-arm/add.rul rux/tests/wp-arm/loop.rul rux/tests/wp-arm/call.rul rux/tests/x64/loop_bound.rul"
if cc -O1 -w -o "$W/peload" "$D/peload.c" && backend w x64.rux 's/^const TARGET_WIN = 0$/const TARGET_WIN = 1/'; then
  for p in $M rux/tests/x64/oob.rul rux/tests/m6-win/region_store_load.rul rux/tests/m4-a64/argc_exit.rul rux/tests/m4-a64/exit_neg.rul; do same w "$p" "$W/peload"; done
else bad "windows: not built"; fi
if backend a aarch64.rux ''; then for p in $M; do same a "$p" python3 -I "$D/a64emu.py"; done
else bad "aarch64: not built"; fi
echo "traps: pass=$pass fail=$fail"
[ $fail -eq 0 ]
