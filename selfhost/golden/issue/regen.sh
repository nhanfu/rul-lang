#!/bin/bash
# selfhost/golden/issue/regen.sh: record the Rust oracle (target/release/rul report-issue) for the
# cases in cases.txt. Each line is TAB-separated: NAME, then one argument per field (no shell quoting).
# The field @FIX@ becomes the synthetic fixture directory. Output per case: NAME.out (stdout+stderr)
# and NAME.code (exit status).
# A field @GH=MODE makes the stub `gh` replay gh/MODE.* (see gh_stub.sh); a field @ORIGIN=URL gives
# the case its own fixture repo with that origin (@ORIGIN=- for none), and @FIX@ then names it.
# Safety: the stub `gh` (gh_stub.sh) is first on PATH. It only replays the files in gh/ and never
# runs a real `gh`, so the Rust build never reaches GitHub. All inputs are synthetic; the fixture is
# a temp git repo with a synthetic origin. Nothing here submits an issue.
set -u
R=$(cd "$(dirname "$0")/../../.." && pwd)
RUL=${RUL:-$R/target/release/rul}
G=$R/selfhost/golden/issue
W=$(mktemp -d "${TMPDIR:-/tmp}/issue-golden.XXXXXX")
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/bin" "$W/fixture"
cp "$G/gh_stub.sh" "$W/bin/gh" && chmod +x "$W/bin/gh" || exit 1
( cd "$W/fixture" && git init -q . && git remote add origin https://github.com/example-org/example-app.git ) || exit 1
export PATH="$W/bin:$PATH" RUL_GH_STUB_DIR="$G/gh"
unset RUL_GH_STUB
n=0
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
  (cd "$fix" && RUL_GH_STUB=$mode "$RUL" report-issue "${args[@]}") > "$G/$name.out" 2>&1
  echo $? > "$G/$name.code"
  n=$((n+1))
done < "$G/cases.txt"
echo "recorded $n cases in $G"
