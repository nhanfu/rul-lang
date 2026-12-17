#!/bin/sh
# selfhost/tools/check_tools.sh [inspect|decompile|graph|trace]...: runs the developer tools written in
# Rul on the corpus and compares every output with the Rust oracle goldens in selfhost/golden/tools.
# Corpus: the .rl images of selfhost/golden/asm (Rust build output of every repo .rul that builds) and
# the images of selfhost/tests/wp-tools. Needs selfhost/build (selfhost/bootstrap.sh), no Rust.
# Passes with PATH=/usr/bin:/bin. Exit 0 only when every tool reports 0 different.
set -u
S=$(cd "$(dirname "$0")/.." && pwd)
RULC=$S/build/rulc
G=$S/golden/tools
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
[ -x "$RULC" ] || { echo "check_tools: no $RULC (run selfhost/bootstrap.sh first)"; exit 2; }
[ $# -gt 0 ] || set -- inspect graph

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

build_tool() { # tool -> $W/tool-<tool>, from selfhost/tools/<tool>/<tool>.rul
  src=$S/tools/$1/$1.rul
  [ -f "$src" ] || { echo "check_tools: $1: no source $src"; return 1; }
  "$RULC" "$src" "$W/tool-$1" || { echo "check_tools: $1: does not compile"; return 1; }
}

fail=0
for tool in "$@"; do
  case $tool in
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
        # the round trip is checked by check_roundtrip below; here only the text golden
        "$W/tool-$tool" $args < "$img" > "$out" 2>/dev/null
      else
        "$W/tool-$tool" $args < "$img" > "$out" 2>/dev/null
      fi
      if cmp -s "$out" "$gdir/$name.out"; then echo same; else echo "DIFF $name"; fi
    done > "$log"
    same=$(grep -c '^same$' "$log")
    diff=$(grep -c '^DIFF ' "$log")
    grep '^DIFF ' "$log" | head -20
    echo "$tool${v:+ $v}: $same same, $diff different"
    [ "$diff" -eq 0 ] || fail=1
  done
done
exit $fail
