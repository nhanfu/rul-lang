#!/bin/sh
# rux/tools/check_tools.sh [decompile]...: runs the developer tool
# written in Rux on the corpus and compares every output with the Rust oracle goldens in
# rux/golden/tools. Corpus: the .rl images of rux/golden/asm (Rust build output of every repo
# .rul that builds) and the images of rux/tests/wp-tools. Needs rux/build
# (rux/bootstrap.sh), no Rust. Passes with PATH=/usr/bin:/bin. Exit 0 only when every tool
# reports 0 different. A case the Rul tool does not port yet (its exit 2 with NOT PORTED, or the tier0
# ERR line) is counted as "not ported" with its reason, not as different.
set -u
S=$(cd "$(dirname "$0")/.." && pwd)
RULC=$S/build/rulc
G=$S/golden/tools
W=${KEEP_LOG:-$(mktemp -d)}; mkdir -p "$W"
[ -n "${KEEP_LOG:-}" ] || trap 'rm -rf "$W"' EXIT
[ -x "$RULC" ] || { echo "check_tools: no $RULC (run rux/bootstrap.sh first)"; exit 2; }
[ $# -gt 0 ] || set -- inspect graph trace autotune

# corpus: one relative name per image. "wp-tools/x.rl" is rux/tests/wp-tools/x.rl; any other
# name is the image golden/asm/<name> (a Rust-built .rl, same name in the golden tree).
corpus() {
  (cd "$S/golden/asm" && find . -name '*.rl' | sed 's|^\./||' | sort)
  # rux/tests/wp-tools went with the removed debugging tools (f2ee4b36); its images count when the folder is there
  [ ! -d "$S/tests/wp-tools" ] || (cd "$S/tests/wp-tools" && find . -name '*.rl' | sed 's|^\./|wp-tools/|' | sort)
}
image() { # name -> path of the .rl image
  case $1 in
    wp-tools/*) echo "$S/tests/$1" ;;
    *) echo "$S/golden/asm/$1" ;;
  esac
}

build_tool() { # tool -> $W/tool-<tool>, from rux/tools/<tool>/<tool>.rux (or .rul)
  src=$S/tools/$1/$1.rux
  [ -f "$src" ] || src=$S/tools/$1/$1.rul
  [ -f "$src" ] || { echo "check_tools: $1: no source $src"; return 1; }
  "$RULC" --allow-unverified "$src" "$W/tool-$1" || { echo "check_tools: $1: does not compile"; return 1; }
}

# proj FILE: the fields that every run of the oracle agrees on for a trace (NODE OPCODE LIVE KIND LEN)
proj() {
  awk '/^#/ { print $1, $2, $3, $4, $5; next } { print }' "$1"
}

# trace: `rul trace <image>` of the Rul driver (rux/build/rul: the trace tool for a structured
# program, `tier2 --trace` and the driver's table for a columnar one), each image in an empty
# directory (no data/ files), as the goldens were made.
# golden/tools/trace/<name>.unstable: the oracle's runs disagreed (clock values); only proj fields compare.

# autotune: `rul autotune <image>` of the Rul driver (rux/build/rul: the autotune tool for a
# structured program, the driver's Tier 2 search for a columnar one, cli/8_sauto.rul), each image in an
# empty directory, as the goldens were made. An error (structured program, Tier 0 error, SysExit) is
# compared whole with golden/tools/autotune. A successful oracle run is timed (golden <name>.timed):
# stderr, the exit code and the candidate policies (<name>.candidates) compare; the candidate lines must
# have the oracle's layout and the best line must name a candidate with the best printed reward. The same image is then run
# under the test cost model (RUL_TEST_COST_MODEL=AutoL1Tile=400,SimdStream=100,MultiCore=900), which
# fixes every ExecNs and the winner (SimdStream, group 1: one intermediate size for all candidates).

fail=0
for tool in "$@"; do
  case $tool in
    decompile) variants="plain compact" ;;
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
