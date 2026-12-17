#!/bin/sh
# selfhost/golden/regen.sh: refreshes all goldens from the Rust oracle target/release/rul; needs that binary, only for refreshing goldens (check.sh compares without rul).
set -u
G=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$G/../.." && pwd)
RUL=${RUL:-$R/target/release/rul}
W=${GOLDEN_TMP:-$R/target/golden-tmp}
rm -rf "$W" "$G/asm" "$G/vfy" "$G/x64" && mkdir -p "$W" "$G/asm" "$G/vfy/mutants" "$G/x64/out" || exit 1
touch "$G/asm/skipped.txt" "$G/vfy/corpus.txt" "$G/vfy/mutants.txt" "$G/x64/skipped.txt" "$G/x64/cases.txt"
printf 'hello there, stdin\n' > "$G/x64/stdin.txt"
verdict() { # file: "accept" or "reject: <first error line>" as rul check prints it
  out=$("$RUL" check "$1" 2>&1 </dev/null); rc=$?
  if [ $rc -eq 0 ]; then echo accept; else echo "reject: $(echo "$out" | head -1 | sed 's/^Error: //')"; fi
}
(cd "$R" && find . -name '*.rul' -not -path './target/*' | sort) > "$W/corpus.txt"
n=0
while read -r p; do
  rel=${p#./}; stem=${rel%.rul}; base=$(basename "$rel" .rul); n=$((n + 1))
  d=$W/a/$n; mkdir -p "$d" "$G/asm/$(dirname "$stem")"; cp "$R/$rel" "$d/$base.rul"
  # M2, asm and col tests: the image is written before the AOT step, so an AOT-rejected build still gives the image
  if (cd "$d" && "$RUL" build "$base.rul" >/dev/null 2>&1 </dev/null) || { case $rel in selfhost/tests/m2/*|selfhost/tests/asm/*|selfhost/tests/col/*) [ -f "$d/build/$base.rl" ];; *) false;; esac; }; then
    cp "$d/build/$base.rl" "$G/asm/$stem.rl"
    echo "$rel $(verdict "$G/asm/$stem.rl")" >> "$G/vfy/corpus.txt"
    for k in 1 2 3; do
      m=$G/vfy/mutants/$stem.$k.rl; mkdir -p "$(dirname "$m")"
      sh "$G/mutate.sh" "$G/asm/$stem.rl" "$m" $((n * 10 + k)) || exit 1
      echo "$stem.$k.rl $(verdict "$m")" >> "$G/vfy/mutants.txt"
    done
  else
    if ! (cd "$d" && "$RUL" inspect "$base.rul" > "$G/asm/$stem.inspect" 2>/dev/null </dev/null); then
      rm -f "$G/asm/$stem.inspect"
      # asm tests of arena directives: negative tests are rejected by Rust at parse time; the assembler must reject them too
      case $rel in selfhost/tests/asm/*) : > "$G/asm/$stem.rustfail" ;; *) echo "$rel (rust build and inspect both fail)" >> "$G/asm/skipped.txt" ;; esac
    fi
    echo "$rel source-only $(verdict "$d/$base.rul")" >> "$G/vfy/corpus.txt"
  fi
done < "$W/corpus.txt"
(cd "$R" && find selfhost/tests/x64 selfhost/tests/m3-x64 selfhost/tests/col -name '*.rul' | sort; find perf bench examples -name '*.rul' | sort) > "$W/x64.txt"
sh "$G/mkarena.sh" "$W" || exit 1
arena_args() { # the f64 arena input (mkarena.sh) that an arena program reads from argv[1]; nothing for other programs
  grep -q '^arena ' "$R/$1" 2>/dev/null || return 0
  case $1 in
    bench/rul50/ref/RUL50-03.rul) echo arena/a16.bin ;;
    perf/c-vs-rul/main.rul) echo arena/a8M.bin ;;
    *) echo arena/a8.bin ;;
  esac
}
n=0
while read -r rel; do
  stem=${rel%.rul}; n=$((n + 1)); d=$W/x/$n; mkdir -p "$d"; cp "$R/$rel" "$d/p.rul"
  if ! (cd "$d" && "$RUL" build p.rul >/dev/null 2>&1 </dev/null); then
    echo "$rel (stage-0 build failed)" >> "$G/x64/skipped.txt"; continue
  fi
  mkdir -p "$G/x64/out/$stem"; k=0; aa=$(arena_args "$rel")
  run_case() { # argument words of one run: stdout, stderr and exit code go to the golden of case k
    k=$((k + 1))
    (cd "$W" && timeout 20 "$d/build/p" "$@" < "$G/x64/stdin.txt" > "$G/x64/out/$stem/$k.stdout" 2> "$G/x64/out/$stem/$k.stderr"); rc=$?
    echo "$rel $k $rc $*" >> "$G/x64/cases.txt"
  }
  case $rel in
    selfhost/tests/col/*) # columnar programs read their data file (argv[1]): each data file, a missing one, none
      for f in dA dB dBad dFr dI dNeg dS dX nope; do run_case "col/$f"; done
      run_case ;;
    *)
      if [ -n "$aa" ]; then run_case $aa
      else
        run_case
        case $rel in selfhost/tests/x64/*|selfhost/tests/m3-x64/*)
          run_case a; run_case a b; run_case abc defghijkl xy; run_case a b c d e ;;
        esac
      fi ;;
  esac
done < "$W/x64.txt"
for s in asm vfy x64; do
  (cd "$G/$s" && find . -type f ! -name SHA256SUMS | sort | xargs sha256sum > SHA256SUMS) || exit 1
done
echo "rul $("$RUL" --version 2>/dev/null | head -1) commit $(git -C "$R" rev-parse --short HEAD)"
echo "asm: $(find "$G/asm" -name '*.rl' | wc -l) images, $(find "$G/asm" -name '*.inspect' | wc -l) inspect, $(wc -l < "$G/asm/skipped.txt") skipped"
echo "vfy: $(wc -l < "$G/vfy/corpus.txt") corpus verdicts, $(wc -l < "$G/vfy/mutants.txt") mutant verdicts"
echo "x64: $(wc -l < "$G/x64/cases.txt") runs, $(wc -l < "$G/x64/skipped.txt") skipped"
