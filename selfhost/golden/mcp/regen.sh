#!/bin/sh
# selfhost/golden/mcp/regen.sh: rebuild the MCP goldens of selfhost/mcp/check_mcp.sh from the Rust
# oracle (`rul-mcp`, stdin/stdout JSON-RPC server, src/bin/rul_mcp.rs). Every input in
# selfhost/tests/wp-mcp/*.in is run through the oracle; the oversize line comes from oversize.sh,
# the rul_test_differential limit lines from t7_big.sh.
# Needs the Rust binary: RUL_MCP=/path/to/rul-mcp (default: <repo root>/target/release/rul-mcp).
# Only for refreshing goldens; check_mcp.sh compares without Rust.
set -u
G=$(cd "$(dirname "$0")" && pwd)
S=$(cd "$G/../.." && pwd)
RUL_MCP=${RUL_MCP:-$S/../target/release/rul-mcp}
[ -x "$RUL_MCP" ] || { echo "regen: no Rust oracle at $RUL_MCP (set RUL_MCP=)"; exit 2; }
# timings differ from run to run: the goldens hold 0 (check_mcp.sh normalizes the same way)
# rul_autotune_schedule: the winner, exec_ns, reward and the schedule of the tuned program depend on
# measured time (check_mcp.sh checks them under the test cost model)
# rul_test_differential: the timings, bandwidth and reward, and the size of the executable (this
# port's x86-64 backend writes another ELF than the Rust one)
# rul_compile_standalone: the timings, and the sizes of the file and its code (this port's backends
# write other bytes than the Rust ones)
norm() { sed -E -e 's/(\\"(assemble|verify|lint|optimize|link)_ns\\":)[0-9]+/\10/g' -e 's/((ASSEMBLE|VERIFY|LINK)_NS: )[0-9]+/\10/g' \
  -e '/AUTOTUNE_COMPLETE/{s/WINNING_SCHEDULE: policy=[A-Za-z0-9]+ fusion_group=[0-9]+/WINNING_SCHEDULE: policy=X fusion_group=X/;s/exec_ns=[0-9]+/exec_ns=0/g;s/reward=[0-9.]+/reward=0/g;s/ fg=[0-9]+ pol=[a-z0-9]+/ fg=X pol=X/g;}' \
  -e '/DIFFERENTIAL_EQUIVALENCE_PASS/{s/(exec|codegen)_ns=[0-9]+/\1_ns=0/g;s/bw_gbps=[0-9.]+/bw_gbps=0/g;s/reward=[0-9.]+/reward=0/g;s/elf_bytes=[0-9]+/elf_bytes=0/g;}' \
  -e '/AOT_ELF64_(SHARED_)?COMPILED/{s/((ELF|MACHINE_CODE)_BYTES: )[0-9]+/\10/g;s/((CODEGEN|TOTAL_COMPILE)_NS: )[0-9]+/\10/g;}'; }
rm -f "$G"/*.out
for f in "$S"/tests/wp-mcp/*.in; do
  name=$(basename "$f" .in)
  "$RUL_MCP" < "$f" > "$G/$name.raw" || { echo "FAIL $name"; exit 1; }
  norm < "$G/$name.raw" > "$G/$name.out" && rm -f "$G/$name.raw"
done
"$S/tests/wp-mcp/oversize.sh" | "$RUL_MCP" > "$G/oversize.out" || { echo "FAIL oversize"; exit 1; }
"$S/tests/wp-mcp/t7_big.sh" | "$RUL_MCP" | norm > "$G/t7_big.out" || { echo "FAIL t7_big"; exit 1; }
# path arguments: run in the workspace of tests/wp-mcp-ws/mkws.sh (see check_mcp.sh); hand_* stay
GW=$S/golden/mcp-ws
mkdir -p "$GW"
find "$GW" -name '*.out' ! -name 'hand_*' -exec rm -f {} +
T=$(mktemp -d)
"$S/tests/wp-mcp-ws/mkws.sh" "$T/d"
for f in "$S"/tests/wp-mcp-ws/*.in; do
  name=$(basename "$f" .in)
  D=$T/d
  case $name in
    hand_*) continue ;;
    w_*) rm -rf "$T/f"; "$S/tests/wp-mcp-ws/mkws.sh" "$T/f"; touch "$T/f/mark"; sleep 0.1; D=$T/f ;;
  esac
  if [ -f "${f%.in}.root" ]; then
    ( cd "$D/ws" && RUL_MCP_WORKSPACE_ROOT=$(cat "${f%.in}.root") "$RUL_MCP" < "$f" ) > "$GW/$name.raw" || { echo "FAIL ws/$name"; exit 1; }
  else
    ( cd "$D/ws" && unset RUL_MCP_WORKSPACE_ROOT && "$RUL_MCP" < "$f" ) > "$GW/$name.raw" || { echo "FAIL ws/$name"; exit 1; }
  fi
  norm < "$GW/$name.raw" > "$GW/$name.out" && rm -f "$GW/$name.raw"
  [ "$D" = "$T/f" ] && "$S/tests/wp-mcp-ws/tree.sh" "$D" >> "$GW/$name.out"
done
rm -rf "$T"
# rul_report_issue (T12): the environment of tests/wp-mcp-issue/mkenv.sh, stub `gh` first on PATH
# (never a real one); hand_* stay
GI=$S/golden/mcp-issue
mkdir -p "$GI"
find "$GI" -name '*.out' ! -name 'hand_*' -exec rm -f {} +
T=$(mktemp -d)
"$S/tests/wp-mcp-issue/mkenv.sh" "$T" >/dev/null
for f in "$S"/tests/wp-mcp-issue/*.in; do
  name=$(basename "$f" .in)
  case $name in hand_*) continue ;; esac
  mode=$(cat "${f%.in}.gh")
  root=; [ -f "${f%.in}.root" ] && root=$(cat "${f%.in}.root")
  ( cd "$T/d/ws" && export PATH="$T/bin:$PATH" RUL_GH_STUB_DIR="$S/golden/issue/gh" RUL_GH_STUB="$mode" &&
    if [ -n "$root" ]; then export RUL_MCP_WORKSPACE_ROOT="$root"; else unset RUL_MCP_WORKSPACE_ROOT; fi &&
    [ "$(command -v gh)" = "$T/bin/gh" ] && "$RUL_MCP" < "$f" 2>/dev/null ) > "$GI/$name.out" || { echo "FAIL issue/$name"; exit 1; }
done
rm -rf "$T"
echo "mcp: $(find "$G" "$GW" "$GI" -name '*.out' | wc -l) goldens"
