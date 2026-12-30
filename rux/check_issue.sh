#!/bin/bash
# Usage: bash rux/check_issue.sh, or rux/check_issue.sh (bash, not sh: it uses bash syntax).
# rux/check_issue.sh: compare the Rux port of `rul report-issue` (rux/issue/parts/*.rux, joined)
# with the Rust oracle recorded in rux/golden/issue (see rux/golden/issue/regen.sh).
# The port is built with rux/build/ruxc (no Rust). A missing toolchain or port exits 1 or 2.
# Each case in cases.txt is run with the same stub `gh` (golden/issue/gh_stub.sh, never the network),
# the same @GH= stub mode and the same synthetic fixture (@ORIGIN= for a case's own origin) as the
# golden capture. Output: NAME.out and NAME.code must both match. A case the port cannot run prints
# `rul-selfhost: unsupported: <reason>` and exits 2; the case is UNSUPPORTED with that reason. Prints `cases: N same, M different, K unsupported`.
# VIA_RUL=1 runs every case through the driver (rux/build/rul report-issue ...) instead.
# Exit status: 1 if any case differs, else 0. UNSUPPORTED alone does not fail the check.
R=$(cd "$(dirname "$0")/.." && pwd)
RUXC=${RUXC:-$R/rux/build/ruxc}   # Rul toolchain from rux/bootstrap.sh: no Rust
G=$R/rux/golden/issue
W=$(mktemp -d "${TMPDIR:-/tmp}/issue-check.XXXXXX")
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/bin" "$W/fixture"
# the port is the parts of rux/issue/parts/*.rux joined in name order (the joined file is not committed)
cat "$R"/rux/issue/parts/*.rux > "$W/report_issue.rux" || exit 1
PORT=${PORT:-$W/report_issue.rux}
cp "$G/gh_stub.sh" "$W/bin/gh" && chmod +x "$W/bin/gh" || exit 1
( cd "$W/fixture" && git init -q . && git remote add origin https://github.com/example-org/example-app.git ) || exit 1
# --file reproducers (relative to the fixture, the working directory of a case): the files in
# golden/issue/files, two directories, a .rul of exactly 32768 bytes and one over, and a sparse
# .rl over the 16 MiB load limit
cp "$G"/files/* "$W/fixture/" && mkdir "$W/fixture/adir" "$W/fixture/d.rl" || exit 1
head -c 32768 /dev/zero | tr '\0' '#' > "$W/fixture/max.rul"
head -c 32769 /dev/zero | tr '\0' '#' > "$W/fixture/over.rul"
truncate -s 17000000 "$W/fixture/huge.rl"
export PATH="$W/bin:$PATH" RUL_GH_STUB_DIR="$G/gh"
unset RUL_GH_STUB
same=0; diff=0; unsup=0
if [ ! -x "$RUXC" ]; then echo "check_issue: no $RUXC (run rux/bootstrap.sh first)"; exit 2; fi
# built as rux/bootstrap.sh builds build/report_issue (--no-kernel): the port is not proved yet (313 obligations, mostly
# indexes of heap and outbuf; doc/design/crash-proof-plan.md, P4), and since 2cdc5b06 ruxc refuses an unproved program
# that narrows to u8, so a plain ruxc build no longer gives the binary that this check is about
if [ ! -f "$PORT" ] || ! "$RUXC" --no-kernel "$PORT" "$W/port" >/dev/null 2>&1 || [ ! -x "$W/port" ]; then
  echo "port does not build: $PORT"; exit 1
fi
# --file runs the Rul driver and assembler that sit next to the port (rul inspect, decompile, check; asm)
ln -s "$R/rux/build/rul" "$W/rul" && ln -s "$R/rux/build/asm" "$W/asm" || exit 1
while IFS= read -r line; do
  case "$line" in ''|\#*) continue ;; esac
  IFS=$'\t' read -r -a fields <<< "$line"
  name=${fields[0]}
  args=(); mode=; fix=$W/fixture
  for ((i = 1; i < ${#fields[@]}; i++)); do
    case "${fields[i]}" in
      @GH=*) mode=${fields[i]#@GH=}; continue ;;
      @ORIGIN=*) # a fixture of its own: a git repo with this origin URL (- for none)
        fix=$W/fx_$name; mkdir -p "$fix" && (cd "$fix" && git init -q . && { [ "${fields[i]}" = @ORIGIN=- ] || git remote add origin "${fields[i]#@ORIGIN=}"; }) || exit 1
        continue ;;
    esac
    a=${fields[i]//@FIX@/$fix}; a=${a//@TAB@/$'\t'}; a=${a//@NL@/$'\n'}; a=${a//@ESC@/$'\e'}; args+=("$a")
  done
  if [ -n "$VIA_RUL" ]; then # VIA_RUL=1: run the case through the driver, `build/rul report-issue ...`
    (cd "$fix" && RUL_GH_STUB=$mode "$R/rux/build/rul" report-issue "${args[@]}") > "$W/$name.out" 2>&1
  else
    (cd "$fix" && RUL_GH_STUB=$mode "$W/port" "${args[@]}") > "$W/$name.out" 2>&1
  fi
  echo $? > "$W/$name.code"
  if [ "$(cat "$W/$name.code")" = 2 ] && grep -q '^rul-selfhost: unsupported: ' "$W/$name.out"; then
    unsup=$((unsup+1)); echo "UNSUPPORTED $name: $(sed -n 's/^rul-selfhost: unsupported: //p' "$W/$name.out" | head -1)"; continue
  fi
  if cmp -s "$W/$name.out" "$G/$name.out" && cmp -s "$W/$name.code" "$G/$name.code"; then
    same=$((same+1))
  else
    diff=$((diff+1)); echo "DIFF $name"
  fi
done < "$G/cases.txt"
echo "cases: $same same, $diff different, $unsup unsupported"
[ "$diff" -eq 0 ]
