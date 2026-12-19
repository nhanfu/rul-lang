#!/bin/sh
# selfhost/mcp/check_mcp.sh: runs the MCP server written in Rul (selfhost/mcp/mcp.rul) on the
# JSON-RPC inputs of selfhost/tests/wp-mcp and compares stdout and exit code with the Rust oracle
# goldens in selfhost/golden/mcp (the oversize line comes from tests/wp-mcp/oversize.sh, the
# rul_test_differential limit lines from tests/wp-mcp/t7_big.sh).
# Covers the implemented methods only: see selfhost/design/mcp.md section 9 for what is not
# ported yet. Needs selfhost/build (selfhost/bootstrap.sh), no Rust. Exit 0 only when 0 differ.
set -u
S=$(cd "$(dirname "$0")/.." && pwd)
RULC=$S/build/rulc
G=$S/golden/mcp
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
[ -x "$RULC" ] || { echo "check_mcp: no $RULC (run selfhost/bootstrap.sh first)"; exit 2; }
"$RULC" "$S/mcp/mcp.rul" "$W/mcp" || { echo "check_mcp: mcp.rul does not compile"; exit 1; }
# the tools that check or assemble a program run the sibling `rul` driver and `asm`; the lint tool also runs `opt`
ln -s "$S/build/rul" "$W/rul"
ln -s "$S/build/asm" "$W/asm"
ln -s "$S/build/opt" "$W/opt"
# rul_report_issue runs the sibling `report_issue` (selfhost/issue, --mcp-stdin)
ln -s "$S/build/report_issue" "$W/report_issue"
# timings differ from run to run: the goldens hold 0 (see golden/mcp/regen.sh)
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

same=0
diff=0
run_case() { # name input-file
  { env -u RUL_TEST_COST_MODEL "$W/mcp" < "$2" 2>/dev/null; echo $? > "$W/code"; } | norm > "$W/out.txt"
  code=$(sed -n 1p "$W/code")
  if [ "$code" -eq 0 ] && cmp -s "$W/out.txt" "$G/$1.out"; then
    same=$((same + 1))
  else
    diff=$((diff + 1))
    echo "DIFF $1 (exit $code)"
  fi
}
for f in "$S"/tests/wp-mcp/*.in; do
  run_case "$(basename "$f" .in)" "$f"
done
"$S/tests/wp-mcp/oversize.sh" > "$W/oversize.in"
run_case oversize "$W/oversize.in"
"$S/tests/wp-mcp/t7_big.sh" > "$W/t7_big.in"
run_case t7_big "$W/t7_big.in"

# path arguments (design/mcp.md D-2): the server runs in the workspace that tests/wp-mcp-ws/mkws.sh
# builds, with RUL_MCP_WORKSPACE_ROOT from NAME.root when there is one (unset otherwise); goldens
# in golden/mcp-ws (hand_* are written by hand: the oracle blocks on them, see mcp.md D-2)
"$S/tests/wp-mcp-ws/mkws.sh" "$W/d"
# w_* write files: each runs in a fresh workspace, and what it wrote (tests/wp-mcp-ws/tree.sh)
# follows its answers in the golden
run_ws() { # name input-file
  D=$W/d
  case $1 in w_*|hand_w_*) rm -rf "$W/f"; "$S/tests/wp-mcp-ws/mkws.sh" "$W/f"; touch "$W/f/mark"; sleep 0.1; D=$W/f ;; esac
  if [ -f "${2%.in}.root" ]; then
    ( cd "$D/ws" && RUL_MCP_WORKSPACE_ROOT=$(cat "${2%.in}.root") env -u RUL_TEST_COST_MODEL "$W/mcp" < "$2" 2>/dev/null; echo $? > "$W/code" ) | norm > "$W/out.txt"
  else
    ( cd "$D/ws" && unset RUL_MCP_WORKSPACE_ROOT && env -u RUL_TEST_COST_MODEL "$W/mcp" < "$2" 2>/dev/null; echo $? > "$W/code" ) | norm > "$W/out.txt"
  fi
  [ "$D" = "$W/f" ] && "$S/tests/wp-mcp-ws/tree.sh" "$D" >> "$W/out.txt"
  code=$(sed -n 1p "$W/code")
  if [ "$code" -eq 0 ] && cmp -s "$W/out.txt" "$S/golden/mcp-ws/$1.out"; then
    same=$((same + 1))
  else
    diff=$((diff + 1))
    echo "DIFF ws/$1 (exit $code)"
  fi
}
for f in "$S"/tests/wp-mcp-ws/*.in; do
  run_ws "$(basename "$f" .in)" "$f"
done

# rul_report_issue (T12): the environment of tests/wp-mcp-issue/mkenv.sh (a git workspace and the
# stub `gh`, first on PATH: no case reaches a real `gh` or the network), stub mode from NAME.gh,
# RUL_MCP_WORKSPACE_ROOT from NAME.root; goldens in golden/mcp-issue (hand_* are written by hand:
# the oracle reads rl_path and project_dir outside the workspace, see mcp.md D-2)
"$S/tests/wp-mcp-issue/mkenv.sh" "$W/i" >/dev/null
for f in "$S"/tests/wp-mcp-issue/*.in; do
  name=$(basename "$f" .in)
  mode=$(cat "${f%.in}.gh")
  root=; [ -f "${f%.in}.root" ] && root=$(cat "${f%.in}.root")
  ( cd "$W/i/d/ws" && export PATH="$W/i/bin:$PATH" RUL_GH_STUB_DIR="$S/golden/issue/gh" RUL_GH_STUB="$mode" &&
    if [ -n "$root" ]; then export RUL_MCP_WORKSPACE_ROOT="$root"; else unset RUL_MCP_WORKSPACE_ROOT; fi &&
    [ "$(command -v gh)" = "$W/i/bin/gh" ] && env -u RUL_TEST_COST_MODEL "$W/mcp" < "$f" 2>/dev/null; echo $? > "$W/code" ) > "$W/out.txt"
  code=$(sed -n 1p "$W/code")
  if [ "$code" -eq 0 ] && cmp -s "$W/out.txt" "$S/golden/mcp-issue/$name.out"; then
    same=$((same + 1))
  else
    diff=$((diff + 1))
    echo "DIFF issue/$name (exit $code)"
  fi
done

# rul_autotune_schedule under the test cost model (the oracle predates it, see golden/mcp-cm/README):
# the normalized answers are the golden, and every tuned program wins SimdStream group 1 with
# exec_ns=100 and has fg=1 pol=simd on every node; a malformed model is golden/mcp-cm/bad_model.out
cm_ok=1
( RUL_TEST_COST_MODEL=AutoL1Tile=400,SimdStream=100,MultiCore=900 "$W/mcp" < "$S/tests/wp-mcp/t8_src.in" 2>/dev/null ) > "$W/cm.raw" || cm_ok=0
norm < "$W/cm.raw" | cmp -s - "$G/t8_src.out" || cm_ok=0
n=$(grep -c AUTOTUNE_COMPLETE "$W/cm.raw")
w=$(grep -c 'WINNING_SCHEDULE: policy=SimdStream fusion_group=1\\nWINNING_TELEMETRY: exec_ns=100 ' "$W/cm.raw")
o=$(grep AUTOTUNE_COMPLETE "$W/cm.raw" | grep -o ' fg=[0-9]* pol=[a-z0-9]*' | grep -vc '^ fg=1 pol=simd$')
[ "$n" -gt 0 ] && [ "$w" = "$n" ] && [ "$o" = 0 ] || cm_ok=0
if [ $cm_ok = 1 ]; then same=$((same + 1)); else diff=$((diff + 1)); echo "DIFF cost-model/t8_src"; fi
head -1 "$S/tests/wp-mcp/t8_src.in" > "$W/cm1.in"
( RUL_TEST_COST_MODEL='AutoL1Tile=x"\y' "$W/mcp" < "$W/cm1.in" 2>/dev/null ) > "$W/cm1.out"
if cmp -s "$W/cm1.out" "$S/golden/mcp-cm/bad_model.out"; then same=$((same + 1)); else diff=$((diff + 1)); echo "DIFF cost-model/bad_model"; fi

echo "mcp: $same same, $diff different"
[ "$diff" -eq 0 ]
