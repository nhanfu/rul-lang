#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
D=$R/selfhost/crosskernel
export PYTHONDONTWRITEBYTECODE=1
if [ "$1" = --trials ]; then exec python3 "$D/trials.py"; fi
pass=0; fail=0
part() {
  if python3 "$D/$@"; then pass=$((pass+1)); else echo "FAIL part $1"; fail=$((fail+1)); fi
}
part test_verdicts.py --strict
part compare.py
part mutate.py
part random_programs.py
part bridge_check.py
echo "crosskernel: pass=$pass fail=$fail"
[ $fail -eq 0 ]
