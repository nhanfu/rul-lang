#!/bin/bash
# selfhost/golden/issue/regen.sh: record the Rust oracle (target/release/rul report-issue) for the
# cases in cases.txt. Each line is TAB-separated: NAME, then one argument per field (no shell quoting).
# The field @FIX@ becomes the synthetic fixture directory. Output per case: NAME.out (stdout+stderr)
# and NAME.code (exit status).
# Safety: a stub `gh` is first on PATH. It always fails, so the Rust build never reaches GitHub and
# records gh_ready=false. All inputs are synthetic; the fixture is a temp git repo with a synthetic
# GitHub origin. Nothing here submits an issue.
set -u
R=$(cd "$(dirname "$0")/../../.." && pwd)
RUL=${RUL:-$R/target/release/rul}
G=$R/selfhost/golden/issue
W=$(mktemp -d "${TMPDIR:-/tmp}/issue-golden.XXXXXX")
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/bin" "$W/fixture"
printf '#!/bin/sh\necho "stub gh: network disabled for golden capture" >&2\nexit 1\n' > "$W/bin/gh"
chmod +x "$W/bin/gh"
( cd "$W/fixture" && git init -q . && git remote add origin https://github.com/example-org/example-app.git ) || exit 1
export PATH="$W/bin:$PATH"
n=0
while IFS= read -r line; do
  case "$line" in ''|\#*) continue ;; esac
  IFS=$'\t' read -r -a fields <<< "$line"
  name=${fields[0]}
  args=()
  for ((i = 1; i < ${#fields[@]}; i++)); do a=${fields[i]//@FIX@/$W/fixture}; a=${a//@TAB@/$'\t'}; a=${a//@NL@/$'\n'}; a=${a//@ESC@/$'\e'}; args+=("$a"); done
  (cd "$W/fixture" && "$RUL" report-issue "${args[@]}") > "$G/$name.out" 2>&1
  echo $? > "$G/$name.code"
  n=$((n+1))
done < "$G/cases.txt"
echo "recorded $n cases in $G"
