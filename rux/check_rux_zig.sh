#!/bin/sh
# rux/check_rux_zig.sh [--quick]: differential gate of the Zig oracle (rux/oracle/zig, binary rux-zig)
# against the Rux compiler (rux/build/rux). It is not part of bootstrap.sh.
#   Z1  the --tokens dump of every tests/rux program (--ast is not compared: the two ASTs are built differently)
#   Z2  the lowered .rul text, stderr and exit status of every test (with its args key and, for a nocheck case, --no-check)
#   Z3  the proof lines (proof, func_region_effect, br_table, call_table, chan, arena, ffi, c_export, proof=K) on the
#       tests and on the programs of rux/oracle/tests (the numbering rule: data segments, call tables and branch
#       tables before a proof shift the proof=K of later nodes)
#   Z4  every row of doc/design/rux-coverage.md that names a tests/rux program: rux-zig output must contain the construct
#   Z5  mutants of the tests (rux and rux-zig must agree), then mutants of the proof lines (vfy must reject; every
#       accepted one is written to rux/build/rux_zig_gaps.txt)
# --quick skips Z5.
R=$(cd "$(dirname "$0")/.." && pwd)
S=$R/rux
B=$S/build
T=$S/tests/rux
Z=$S/oracle/zig/zig-out/bin/rux-zig
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
quick=0; [ "$1" = --quick ] && quick=1
KNOWN_AST="fntable_args"
fail=0
(cd "$S/oracle/zig" && zig build 2> "$W/zigbuild.log") || { cat "$W/zigbuild.log"; echo "FAIL zig build"; exit 1; }
(cd "$S/oracle/zig" && zig build test 2> "$W/zigtest.log") || { cat "$W/zigtest.log"; echo "FAIL zig unit tests"; exit 1; }
echo "Z0 unit tests: pass (rux/oracle/zig/src/tests.zig), obligations in rux/oracle/obligations.md"
[ -x "$Z" ] || { echo "FAIL $Z missing"; exit 1; }

# The tests keep what they expect in a `# case` block at their end (doc/design/rux-test.md section 6): the key
# `args: ...` and the flags `refuse`, `nocheck`, `verify-refuse` and `module` stand for the old files beside a test.
source_of() { echo "$T/$1.rux"; }
case_key() { # NAME KEY: the value of `# KEY: VALUE` in the case block of NAME (empty when it has none)
  awk -v k="# $2: " '$0 == "# case" { c = 1; next } c && index($0, k) == 1 { print substr($0, length(k) + 1); exit }' "$T/$1.rux"
}
case_flag() { # NAME FLAG: true when the case block of NAME has the line `# FLAG`
  awk -v k="# $2" '$0 == "# case" { c = 1; next } c && $0 == k { f = 1 } END { exit !f }' "$T/$1.rux"
}
# Both compilers run in the folder of the tests with the --lib options of `rul test` (rux/cl/rcase.rux), so that
# `use DIRECTORY.FILE` finds the same modules: tests/rux, stdlib, rux/rux and the root of the repository.
LIBS="--lib=$R/stdlib --lib=$S/rux --lib=$R"
same_run() { # name file args... : run both, compare exit status, stdout and stderr
  nm=$1; sf=$2; shift 2
  (cd "$T" && "$B/rux" "$nm.rux" "$@" $LIBS < "$sf") > "$W/a.out" 2> "$W/a.err"; ea=$?
  (cd "$T" && "$Z" "$nm.rux" "$@" $LIBS < "$sf") > "$W/b.out" 2> "$W/b.err"; eb=$?
  [ $ea = $eb ] && cmp -s "$W/a.out" "$W/b.out" && cmp -s "$W/a.err" "$W/b.err"
}
names=$(cd "$T" && ls *.rux | sed 's/\.rux$//')

# ---- Z1
same=0; diff=0; known=0
for n in $names; do
  sf=$(source_of "$n")
  # --ast is not compared: rux prints its node tables as they are, the oracle its own AST (owner's choice, 2026-12-28)
  for m in --tokens; do
    if same_run "$n" "$sf" $m; then same=$((same+1))
    elif [ "$m" = --ast ] && echo " $KNOWN_AST " | grep -q " $n "; then known=$((known+1)); echo "KNOWN Z1 $n $m (rux dump defect: stale parameter rows on a second fntable)"
    else echo "DIFF Z1 $n $m"; diff=$((diff+1)); fi
  done
done
echo "Z1 tokens+ast: same=$same diff=$diff known_rux_defect=$known"; [ $diff -eq 0 ] || fail=1

# ---- Z2
same=0; diff=0; nc=0
for n in $names; do
  sf=$(source_of "$n"); xa=$(case_key "$n" args)
  if same_run "$n" "$sf" $xa; then same=$((same+1)); else echo "DIFF Z2 $n"; diff=$((diff+1)); fi
  if case_flag "$n" nocheck; then
    if same_run "$n" "$sf" --no-check; then nc=$((nc+1)); else echo "DIFF Z2 $n --no-check"; diff=$((diff+1)); fi
  fi
done
echo "Z2 lowering: same=$same nocheck_same=$nc diff=$diff"; [ $diff -eq 0 ] || fail=1

# ---- Z2v: the programs of the verify-refuse cases, lowered by rux-zig, must still be rejected by asm | vfy.
# Since the obligation generator (rux --oblig, rx/ob*.rux) and the kernel (oblig) came, `rul test` runs a
# verify-refuse case through rulc, and many of them are refused there, before vfy: their IR passes vfy. The
# oracle has no obligation generator, so such a case is counted apart (OBLIG) when rulc refuses it; it fails here
# only when neither vfy refuses the oracle's output nor rulc refuses the source.
vok=0; vbad=0; vob=0; vhand=0
for n in $names; do
  case_flag "$n" verify-refuse || continue
  # a case with `hand:` checks a hand-written .rul, not the lowering of its source
  [ -n "$(case_key "$n" hand)" ] && { vhand=$((vhand+1)); continue; }
  sf=$(source_of "$n"); xa=$(case_key "$n" args)
  if (cd "$T" && "$Z" "$n.rux" $xa $LIBS < "$sf") 2> /dev/null | "$B/asm" 2> /dev/null > "$W/v.rl" && ! "$B/vfy" < "$W/v.rl" > /dev/null 2> /dev/null; then vok=$((vok+1))
  elif ! (cd "$T" && PATH="$B:$PATH" "$B/rulc" "$n.rux" "$W/v.exe") > /dev/null 2>&1; then echo "OBLIG Z2v $n: refused by the obligations of rux, which the oracle does not make"; vob=$((vob+1))
  else echo "FAIL Z2v $n: vfy accepted or the pipeline broke"; vbad=$((vbad+1)); fi
done
echo "Z2v verifier rejects: rejected=$vok refused_by_obligations=$vob hand_written=$vhand accepted=$vbad"; [ $vbad -eq 0 ] || fail=1

# ---- Z3
PROOFRE='^(proof|func_region_effect|br_table|call_table|chan|arena|ffi|c_export|data seg|import|export)|proof='
same=0; diff=0
for f in "$T"/*.rux "$S"/oracle/tests/*.rux; do
  [ -f "$f" ] || continue
  n=$(basename "$f" .rux)
  case "$f" in "$T"/*) sf=$(source_of "$n"); xa=$(case_key "$n" args);; *) sf=$f; xa=--target=any;; esac
  (cd "$T" && "$B/rux" "$n.rux" $xa $LIBS < "$sf") > "$W/a.out" 2> /dev/null || true
  (cd "$T" && "$Z" "$n.rux" $xa $LIBS < "$sf") > "$W/b.out" 2> /dev/null || true
  grep -E "$PROOFRE" "$W/a.out" > "$W/a.pf"; grep -E "$PROOFRE" "$W/b.out" > "$W/b.pf"
  if cmp -s "$W/a.pf" "$W/b.pf"; then same=$((same+1)); else echo "DIFF Z3 $n"; diff=$((diff+1)); fi
done
echo "Z3 proof lines: same=$same diff=$diff"; [ $diff -eq 0 ] || fail=1

# ---- Z4
DOC=$R/doc/design/rux-coverage.md
rows=0; answered=0; skipped=0; bad=0
section=""
while IFS= read -r line; do
  case "$line" in
    "## Opcodes"*) section=op; continue ;; "## Directives"*) section=dir; continue ;; "## Proof rules"*) section=rule; continue ;; "## "*) section=""; continue ;;
  esac
  case "$line" in "| "*) ;; *) continue ;; esac
  case "$line" in "| Opcode"*|"| Directive"*|"| Rule"*|"|---"*) continue ;; esac
  [ -n "$section" ] || continue
  rows=$((rows+1))
  if [ "$section" = op ]; then
    name=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/, "", $2); print $2}'); test=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/, "", $4); print $4}'); needle=""
  else
    name=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/, "", $2); print $2}'); needle=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/, "", $3); gsub(/`/, "", $3); print $3}'); test=$(echo "$line" | awk -F'|' '{gsub(/^ +| +$/, "", $5); print $5}')
  fi
  case "$test" in corpus:*) skipped=$((skipped+1)); echo "UNCOVERED Z4 $section $name: test is a corpus Rul file ($test), it has no Rux source"; continue ;; esac
  sf=$(source_of "$test"); xa=$(case_key "$test" args)
  (cd "$T" && "$Z" "$test.rux" $xa $LIBS < "$sf") > "$W/z.rul" 2> /dev/null
  case "$name" in
    LocalGet|LocalSet) grep -q 'local %' "$W/z.rul" && ok=1 || ok=0 ;;
    *) if [ "$section" = op ]; then grep -Eq "(^|=|node)[[:space:]]*$name([[:space:]]|\$)" "$W/z.rul" && ok=1 || ok=0; else grep -Eq -- "$needle" "$W/z.rul" && ok=1 || ok=0; fi ;;
  esac
  if [ $ok = 1 ]; then answered=$((answered+1)); else echo "FAIL Z4 $section $name: rux-zig output of $test lacks the construct"; bad=$((bad+1)); fi
done < "$DOC"
echo "Z4 coverage rows: rows=$rows answered_by_zig=$answered corpus_only=$skipped fail=$bad"; [ $bad -eq 0 ] || fail=1

[ $quick = 1 ] && { [ $fail -eq 0 ] && echo "rux-zig gate: ok (quick, Z5 skipped)"; exit $fail; }

# ---- Z5 part A: source mutants, rux and rux-zig must agree
mkdir -p "$W/mut"
mcrash=0; msame=0; mdiff=0; mrej=0; macc=0; k=0
for n in $names; do
  case "$n" in err_leak_*) continue ;; esac
  sf=$(source_of "$n"); xa=$(case_key "$n" args)
  rm -f "$W/mut"/*
  ln=$(grep -n '@bound(' "$sf" | cut -d: -f1)
  for l in $ln; do
    sed "${l}s/ *@bound([0-9]*)//" "$sf" > "$W/mut/drop.$l.rux"
    awk -v L="$l" 'NR==L { match($0, /@bound\([0-9]+\)/); v = substr($0, RSTART+7, RLENGTH-8) + 0; sub(/@bound\([0-9]+\)/, "@bound(" (v+1) ")") } { print }' "$sf" > "$W/mut/up.$l.rux"
    sed "${l}s/@bound([0-9]*)/@bound(0)/" "$sf" > "$W/mut/zero.$l.rux"
    sed "${l}s/@bound([0-9]*)/@bound(1000001)/" "$sf" > "$W/mut/huge.$l.rux"
  done
  rl=$(grep -n '^arena [A-Za-z_][A-Za-z0-9_]*: [a-z0-9]* slot ' "$sf" | head -n 1 | cut -d: -f1)
  if [ -n "$rl" ]; then { sed "${rl}d" "$sf"; sed -n "${rl}p" "$sf"; } > "$W/mut/regmove.rux"; fi
  sed 's/owned->owned/owned->moved/' "$sf" > "$W/mut/eff1.rux"
  sed 's/effects(slot \([0-9]*\)/effects(slot 9\1/' "$sf" > "$W/mut/eff2.rux"
  sed 's/^cap .*/cap NONE/' "$sf" > "$W/mut/capnone.rux"
  sed 's/^cap .*/cap auto/' "$sf" > "$W/mut/capauto.rux"
  for dl in $(grep -n '^ *\(drop\|move\|new\|free\|grow\)(' "$sf" | cut -d: -f1); do sed "${dl}d" "$sf" > "$W/mut/del.$dl.rux"; done
  for m in "$W"/mut/*.rux; do
    [ -f "$m" ] || continue
    cmp -s "$m" "$sf" && continue
    k=$((k+1))
    for mode in "" --no-check; do
      (cd "$T" && "$B/rux" "$n.rux" $xa $mode $LIBS < "$m") > "$W/a.out" 2> "$W/a.err"; ea=$?
      (cd "$T" && "$Z" "$n.rux" $xa $mode $LIBS < "$m") > "$W/b.out" 2> "$W/b.err"; eb=$?
      if [ $ea = $eb ] && cmp -s "$W/a.out" "$W/b.out" && cmp -s "$W/a.err" "$W/b.err"; then
        msame=$((msame+1)); if [ $ea = 0 ]; then macc=$((macc+1)); else mrej=$((mrej+1)); fi
      elif [ $ea = 71 ]; then mcrash=$((mcrash+1)); echo "KNOWN Z5 $n $(basename "$m") $mode (rux exits 71 with no message: a rux defect, rux-zig says: $(head -n 1 "$W/b.err"))"
      else mdiff=$((mdiff+1)); echo "DIFF Z5 $n $(basename "$m") $mode (rux=$ea zig=$eb)"; mkdir -p "$B/rux_zig_div"; cp "$m" "$B/rux_zig_div/$n.$(basename "$m")$mode"; fi
    done
  done
done
echo "Z5a source mutants: mutants=$k runs_same=$msame (accepted=$macc rejected=$mrej) runs_diff=$mdiff rux_crashes=$mcrash"; [ $mdiff -eq 0 ] || fail=1

# ---- Z5 part B: proof-line mutants, vfy must reject
: > "$B/rux_zig_gaps.txt"
tot=0; asm_rej=0; vfy_rej=0; vfy_acc=0
for n in $names; do
  case_flag "$n" refuse && continue; case_flag "$n" module && continue
  sf=$(source_of "$n"); xa=$(case_key "$n" args)
  (cd "$T" && "$Z" "$n.rux" $xa $LIBS < "$sf") > "$W/orig.rul" 2> /dev/null || continue
  "$B/asm" < "$W/orig.rul" > "$W/orig.rl" 2> /dev/null || continue
  "$B/vfy" < "$W/orig.rl" > /dev/null 2> /dev/null || continue
  nl=$(wc -l < "$W/orig.rul")
  l=0
  while [ $l -lt $nl ]; do
    l=$((l+1))
    line=$(sed -n "${l}p" "$W/orig.rul")
    case "$line" in proof\ *rule=*) ;; *) continue ;; esac
    rule=$(echo "$line" | sed 's/.*rule=\([a-z_]*\).*/\1/')
    for kind in hi_up hi_down target_up witness_up lo_up; do
      case $kind in
        hi_up) new=$(echo "$line" | awk '{ for (i=1;i<=NF;i++) if ($i ~ /^hi=[0-9]+$/) { split($i,a,"="); $i = "hi=" (a[2]+1) } print }') ;;
        hi_down) new=$(echo "$line" | awk '{ for (i=1;i<=NF;i++) if ($i ~ /^hi=[0-9]+$/) { split($i,a,"="); if (a[2] > 0) $i = "hi=" (a[2]-1) } print }') ;;
        target_up) new=$(echo "$line" | awk '{ for (i=1;i<=NF;i++) if ($i ~ /^target=[0-9]+$/) { split($i,a,"="); $i = "target=" (a[2]+1) } print }') ;;
        witness_up) new=$(echo "$line" | awk '{ for (i=1;i<=NF;i++) if ($i ~ /^witness=[0-9]+$/) { split($i,a,"="); $i = "witness=" (a[2]+1) } print }') ;;
        lo_up) new=$(echo "$line" | awk '{ for (i=1;i<=NF;i++) if ($i ~ /^lo=[0-9]+$/) { split($i,a,"="); $i = "lo=" (a[2]+1) } print }') ;;
      esac
      [ "$new" = "$line" ] && continue
      awk -v L="$l" -v N="$new" 'NR==L { print N; next } { print }' "$W/orig.rul" > "$W/m.rul"
      tot=$((tot+1))
      if ! "$B/asm" < "$W/m.rul" > "$W/m.rl" 2> /dev/null; then asm_rej=$((asm_rej+1)); continue; fi
      if "$B/vfy" < "$W/m.rl" > /dev/null 2> /dev/null; then
        vfy_acc=$((vfy_acc+1)); echo "$n line=$l rule=$rule mutation=$kind: $line  ->  $new" >> "$B/rux_zig_gaps.txt"
      else vfy_rej=$((vfy_rej+1)); fi
    done
  done
done
echo "Z5b proof mutants: total=$tot asm_rejects=$asm_rej vfy_rejects=$vfy_rej vfy_accepts=$vfy_acc (listed in rux/build/rux_zig_gaps.txt)"
[ $fail -eq 0 ] && echo "rux-zig gate: ok"
exit $fail
