#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
D=$R/selfhost/crosskernel
export PYTHONDONTWRITEBYTECODE=1
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
start() {
  name=$1; shift
  names="$names $name"
  ( "$@" > "$W/$name.out" 2>&1; echo $? > "$W/$name.code" ) &
}
start laws python3 "$D/test_laws.py"
start extension python3 "$D/test_extension.py"
start instances python3 "$D/law_instances.py"
start derived python3 "$D/law_files.py"
start programs python3 "$R/selfhost/cost/test_programs.py"
start random python3 "$R/selfhost/cost/random_ghost.py" 1500
start bounds python3 "$R/selfhost/cost/test_bounds.py"
start steps python3 "$R/selfhost/cost/random_cost.py" 600
start least python3 "$R/selfhost/cost/random_min.py" 600
start targets python3 "$R/selfhost/cost/test_targets.py"
start paths python3 "$R/selfhost/cost/random_paths.py" 3000
wait
pass=0; fail=0
for name in $names; do
  cat "$W/$name.out"
  if [ "$(cat "$W/$name.code")" = 0 ]; then pass=$((pass+1)); else echo "FAIL part $name"; fail=$((fail+1)); fi
done
echo "cost: pass=$pass fail=$fail"
[ $fail -eq 0 ]
