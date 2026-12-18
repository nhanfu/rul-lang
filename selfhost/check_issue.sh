#!/bin/bash
# selfhost/check_issue.sh: compare the Rul port of `rul report-issue` (selfhost/issue/report_issue.rul)
# with the Rust oracle recorded in selfhost/golden/issue (see selfhost/golden/issue/regen.sh).
# The port is built with selfhost/build/rulc (no Rust). A missing toolchain or port exits 1 or 2.
# Each case in cases.txt is run with the same stub `gh` and synthetic fixture as the golden capture.
# Output: NAME.out and NAME.code must both match. If the Rul program is missing or a case cannot run
# (for example a path that needs the network or a process spawn the Rul runtime does not have yet),
# the port prints `rul-selfhost: unsupported: <reason>` and exits 2; the case is UNSUPPORTED with that reason. Prints `cases: N same, M different, K unsupported`.
# VIA_RUL=1 runs every case through the driver (selfhost/build/rul report-issue ...) instead.
# Exit status: 1 if any case differs, else 0. UNSUPPORTED alone does not fail the check.
R=$(cd "$(dirname "$0")/.." && pwd)
RULC=${RULC:-$R/selfhost/build/rulc}   # Rul toolchain from selfhost/bootstrap.sh: no Rust
PORT=${PORT:-$R/selfhost/issue/report_issue.rul}
G=$R/selfhost/golden/issue
W=$(mktemp -d "${TMPDIR:-/tmp}/issue-check.XXXXXX")
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/bin" "$W/fixture"
printf '#!/bin/sh\necho "stub gh: network disabled for golden capture" >&2\nexit 1\n' > "$W/bin/gh"
chmod +x "$W/bin/gh"
( cd "$W/fixture" && git init -q . && git remote add origin https://github.com/example-org/example-app.git ) || exit 1
export PATH="$W/bin:$PATH"
same=0; diff=0; unsup=0
if [ ! -x "$RULC" ]; then echo "check_issue: no $RULC (run selfhost/bootstrap.sh first)"; exit 2; fi
if [ ! -f "$PORT" ] || ! "$RULC" "$PORT" "$W/port" >/dev/null 2>&1 || [ ! -x "$W/port" ]; then
  echo "port does not build: $PORT"; exit 1
fi
while IFS= read -r line; do
  case "$line" in ''|\#*) continue ;; esac
  IFS=$'\t' read -r -a fields <<< "$line"
  name=${fields[0]}
  args=()
  for ((i = 1; i < ${#fields[@]}; i++)); do a=${fields[i]//@FIX@/$W/fixture}; a=${a//@TAB@/$'\t'}; a=${a//@NL@/$'\n'}; a=${a//@ESC@/$'\e'}; args+=("$a"); done
  if [ -n "$VIA_RUL" ]; then # VIA_RUL=1: run the case through the driver, `build/rul report-issue ...`
    (cd "$W/fixture" && "$R/selfhost/build/rul" report-issue "${args[@]}") > "$W/$name.out" 2>&1
  else
    (cd "$W/fixture" && "$W/port" "${args[@]}") > "$W/$name.out" 2>&1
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
