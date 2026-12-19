#!/bin/sh
# selfhost/tools/check_tools.sh [inspect|graph|trace|autotune]...: runs the developer tools
# written in Rul on the corpus and compares every output with the Rust oracle goldens in
# selfhost/golden/tools. Corpus: the .rl images of selfhost/golden/asm (Rust build output of every repo
# .rul that builds) and the images of selfhost/tests/wp-tools. Needs selfhost/build
# (selfhost/bootstrap.sh), no Rust. Passes with PATH=/usr/bin:/bin. Exit 0 only when every tool
# reports 0 different. A case the Rul tool does not port yet (its exit 2 with NOT PORTED, or the tier0
# ERR line) is counted as "not ported" with its reason, not as different.
set -u
S=$(cd "$(dirname "$0")/.." && pwd)
RULC=$S/build/rulc
G=$S/golden/tools
W=${KEEP_LOG:-$(mktemp -d)}; mkdir -p "$W"
[ -n "${KEEP_LOG:-}" ] || trap 'rm -rf "$W"' EXIT
[ -x "$RULC" ] || { echo "check_tools: no $RULC (run selfhost/bootstrap.sh first)"; exit 2; }
[ $# -gt 0 ] || set -- inspect graph trace autotune

# corpus: one relative name per image. "wp-tools/x.rl" is selfhost/tests/wp-tools/x.rl; any other
# name is the image golden/asm/<name> (a Rust-built .rl, same name in the golden tree).
corpus() {
  (cd "$S/golden/asm" && find . -name '*.rl' | sed 's|^\./||' | sort)
  (cd "$S/tests/wp-tools" && find . -name '*.rl' | sed 's|^\./|wp-tools/|' | sort)
}
image() { # name -> path of the .rl image
  case $1 in
    wp-tools/*) echo "$S/tests/$1" ;;
    *) echo "$S/golden/asm/$1" ;;
  esac
}

build_tool() { # tool -> $W/tool-<tool>, from selfhost/tools/<tool>/<tool>.rux (or .rul)
  src=$S/tools/$1/$1.rux
  [ -f "$src" ] || src=$S/tools/$1/$1.rul
  [ -f "$src" ] || { echo "check_tools: $1: no source $src"; return 1; }
  "$RULC" "$src" "$W/tool-$1" || { echo "check_tools: $1: does not compile"; return 1; }
}

# proj FILE: the fields that every run of the oracle agrees on for a trace (NODE OPCODE LIVE KIND LEN)
proj() {
  awk '/^#/ { print $1, $2, $3, $4, $5; next } { print }' "$1"
}

# trace: `rul trace <image>` of the Rul driver (selfhost/build/rul: the trace tool for a structured
# program, `tier2 --trace` and the driver's table for a columnar one), each image in an empty
# directory (no data/ files), as the goldens were made.
# golden/tools/trace/<name>.unstable: the oracle's runs disagreed (clock values); only proj fields compare.
check_trace() {
  [ -x "$S/build/rul" ] || { echo "check_tools: no $S/build/rul (run selfhost/bootstrap.sh first)"; return 1; }
  T=$G/trace
  log=$W/trace.log
  : > "$log"
  mkdir -p "$W/run"
  corpus | while read -r name; do
    img=$(image "$name")
    (cd "$W/run" && "$S/build/rul" trace "$img" > "$W/t.out" 2> "$W/t.err"; echo $? > "$W/t.exit")
    if [ "$(cat "$W/t.exit")" = 2 ] && grep -q '^rul-selfhost: ' "$W/t.err"; then
      echo "notport $name|$(grep '^rul-selfhost: ' "$W/t.err" | head -1 | cut -c15-84)" >> "$log"
      continue
    fi
    ok=1
    if [ -f "$T/$name.unstable" ]; then
      proj "$W/t.out" > "$W/t.p"; proj "$T/$name.out" > "$W/g.p"
      cmp -s "$W/t.p" "$W/g.p" || ok=0
    else
      cmp -s "$W/t.out" "$T/$name.out" || ok=0
    fi
    cmp -s "$W/t.err" "$T/$name.err" || ok=0
    cmp -s "$W/t.exit" "$T/$name.exit" || ok=0
    if [ $ok = 1 ]; then echo "same $name" >> "$log"; else echo "DIFF $name" >> "$log"; fi
  done
  same=$(grep -c '^same ' "$log")
  diff=$(grep -c '^DIFF ' "$log")
  np=$(grep -c '^notport ' "$log")
  grep '^DIFF ' "$log" | head -20
  echo "trace: $same same, $diff different, $np not ported"
  grep '^notport ' "$log" | cut -d'|' -f2 | sort | uniq -c | sort -rn | head -8
  [ "$diff" -eq 0 ]
}

# autotune: `rul autotune <image>` of the Rul driver (selfhost/build/rul: the autotune tool for a
# structured program, the driver's Tier 2 search for a columnar one, cli/8_sauto.rul), each image in an
# empty directory, as the goldens were made. An error (structured program, Tier 0 error, SysExit) is
# compared whole with golden/tools/autotune. A successful oracle run is timed (golden <name>.timed):
# stderr, the exit code and the candidate policies (<name>.candidates) compare; the candidate lines must
# have the oracle's layout and the best line must name a candidate with the best printed reward. The same image is then run
# under the test cost model (RUL_TEST_COST_MODEL=AutoL1Tile=400,SimdStream=100,MultiCore=900), which
# fixes every ExecNs and the winner (SimdStream, group 1: one intermediate size for all candidates).
check_autotune() {
  [ -x "$S/build/rul" ] || { echo "check_tools: no $S/build/rul (run selfhost/bootstrap.sh first)"; return 1; }
  T=$G/autotune
  log=$W/autotune.log
  : > "$log"
  mkdir -p "$W/run"
  corpus | while read -r name; do
    img=$(image "$name")
    (cd "$W/run" && env -u RUL_TEST_COST_MODEL "$S/build/rul" autotune "$img" > "$W/a.out" 2> "$W/a.err" < /dev/null; echo $? > "$W/a.exit")
    if [ "$(cat "$W/a.exit")" = 2 ] && grep -q '^rul-selfhost: ' "$W/a.err"; then
      echo "notport $name|$(grep '^rul-selfhost: ' "$W/a.err" | head -1 | cut -c15-84)" >> "$log"
      continue
    fi
    ok=1
    cmp -s "$W/a.err" "$T/$name.err" || ok=0
    cmp -s "$W/a.exit" "$T/$name.exit" || ok=0
    if [ -f "$T/$name.timed" ]; then
      sed -n 's/^  - Policy=\([A-Za-z0-9]*\).*/\1/p' "$W/a.out" > "$W/a.cand"
      cmp -s "$W/a.cand" "$T/$name.candidates" || ok=0
      awk '
        NR == 1 { if ($0 !~ /^\[RUL AUTOTUNE OK\] BestPolicy=[A-Za-z0-9]+ \(group=[01]\) \| ExecNs=[0-9]+ \| Bandwidth=[0-9]+\.[0-9][0-9] GB\/s \| RewardScore=[0-9]+\.[0-9][0-9]$/) bad = 1
                  split($0, h, /BestPolicy=| \(group=|\) \| ExecNs=| \| Bandwidth=| GB\/s \| RewardScore=/); next }
        { if ($0 !~ /^  - Policy=[A-Za-z0-9]+ +\| ExecNs=[0-9]+ +\| BW= *[0-9]+\.[0-9][0-9] GB\/s \| Reward=[0-9]+\.[0-9][0-9]$/) bad = 1
          n++; split($0, c, /Policy=| +\| ExecNs=| +\| BW= *| GB\/s \| Reward=/)
          g = (n == 1) ? 0 : 1
          if (n == 1 || c[5] + 0 > best + 0) best = c[5]
          if (h[2] == c[2] && h[3] == g && h[4] == c[3]) { hit = 1; hr = c[5] } }
        END { if (bad || n != 4 || !hit || hr != best || h[6] != best) exit 1 }' "$W/a.out" || ok=0
      (cd "$W/run" && RUL_TEST_COST_MODEL=AutoL1Tile=400,SimdStream=100,MultiCore=900 "$S/build/rul" autotune "$img" > "$W/m.out" 2> "$W/m.err" < /dev/null) || ok=0
      head -1 "$W/m.out" | grep -q '^\[RUL AUTOTUNE OK\] BestPolicy=SimdStream (group=1) | ExecNs=100 |' || ok=0
      [ "$(sed -n 's/^  - Policy=[A-Za-z0-9]* *| ExecNs=\([0-9]*\) .*/\1/p' "$W/m.out" | tr '\n' ' ')" = "400 400 100 900 " ] || ok=0
      cmp -s "$W/m.err" "$T/$name.err" || ok=0
    else
      cmp -s "$W/a.out" "$T/$name.out" || ok=0
    fi
    if [ $ok = 1 ]; then echo "same $name" >> "$log"; else echo "DIFF $name" >> "$log"; fi
  done
  same=$(grep -c '^same ' "$log")
  diff=$(grep -c '^DIFF ' "$log")
  np=$(grep -c '^notport ' "$log")
  grep '^DIFF ' "$log" | head -20
  echo "autotune: $same same, $diff different, $np not ported"
  grep '^notport ' "$log" | cut -d'|' -f2 | sort | uniq -c | sort -rn | head -8
  [ "$diff" -eq 0 ]
}

fail=0
for tool in "$@"; do
  case $tool in
    trace) check_trace || fail=1; continue ;;
    autotune) check_autotune || fail=1; continue ;;
    inspect) variants="" ;;
    graph) variants="json dot mermaid" ;;
    decompile) variants="plain compact" ;;
    trace) variants="" ;;
    *) echo "check_tools: unknown tool $tool"; exit 2 ;;
  esac
  build_tool "$tool" || { fail=1; continue; }
  for v in ${variants:-x}; do
    case $tool in
      graph) args="--format $v"; gdir=$G/graph/$v ;;
      decompile) if [ "$v" = compact ]; then args="--compact"; else args=""; fi; gdir=$G/decompile/$v ;;
      *) args=""; gdir=$G/$tool ;;
    esac
    [ "$v" = x ] && gdir=$G/$tool
    log=$W/$tool-$v.log
    corpus | while read -r name; do
      img=$(image "$name")
      out=$W/out.txt
      if [ "$tool" = decompile ]; then
        # a case the port does not handle: exit 2 with NOT PORTED on stderr, counted as "not ported"
        "$W/tool-$tool" $args < "$img" > "$out" 2> "$W/err.txt"; code=$?
        if [ $code = 2 ] && grep -q '^NOT PORTED' "$W/err.txt"; then
          echo "notport $name|$(head -1 "$W/err.txt" | cut -c1-90)"; continue
        fi
      else
        "$W/tool-$tool" $args < "$img" > "$out" 2>/dev/null
      fi
      if cmp -s "$out" "$gdir/$name.out"; then echo same; else echo "DIFF $name"; fi
    done > "$log"
    same=$(grep -c '^same$' "$log")
    diff=$(grep -c '^DIFF ' "$log")
    np=$(grep -c '^notport ' "$log")
    grep '^DIFF ' "$log" | head -20
    if [ "$tool" = decompile ]; then
      echo "$tool${v:+ $v}: $same same, $diff different, $np not ported"
      grep '^notport ' "$log" | cut -d'|' -f2 | sort | uniq -c | sort -rn | head -8
    else
      echo "$tool${v:+ $v}: $same same, $diff different"
    fi
    [ "$diff" -eq 0 ] || fail=1
  done
done
exit $fail
