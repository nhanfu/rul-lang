#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
name=; ok=1; names=
begin() { name=$1; ok=1; mkdir "$W/t.$name"; cd "$W/t.$name" || exit 1; }
bad() { echo "FAIL $name: $1"; ok=0; }
finish() { if [ $ok = 1 ]; then echo "PASS $name"; fi; }
run() { want=$1; shift; timeout 60 "$W/employee" "$@" < /dev/null > out 2> err; code=$?; [ "$code" = "$want" ] || bad "exit $code, not $want: employee $* ($(head -n 1 err))"; }
is() { printf "$2" > want; cmp -s "$1" want || bad "$1 differs: $(head -n 2 "$1" | tr '\n' ' ')"; }
staff() {
  awk -v n="$1" 'BEGIN { print "["; for (i = 1; i <= n; i++) printf "  {\"id\": %d, \"name\": \"Name %d\", \"role\": \"role%d\", \"salary\": %d}%s\n", i, i, i % 3, i * 10, i < n ? "," : ""; print "]" }'
}
"$R/selfhost/build/rulc" "$R/examples/employee/employee.rux" "$W/employee" 2> "$W/build.err" || echo "the app does not build: $(head -n 1 "$W/build.err")"

names="$names app_add_list"
(
begin app_add_list
: > staff.json
run 0 staff.json add 7 "Ann Lee" dev 1200
run 0 staff.json list
is out '7\tAnn Lee\tdev\t1200\n'
is err ''
finish
) > "$W/log.app_add_list" 2>&1 &

names="$names app_paged_find"
(
begin app_paged_find
staff 20 > staff.json
run 0 staff.json find 9
is out '9\tName 9\trole0\t90\n'
run 0 staff.json find 20
is out '20\tName 20\trole2\t200\n'
finish
) > "$W/log.app_paged_find" 2>&1 &

names="$names app_pages"
(
begin app_pages
for n in 0 1 7 8 9 16 17; do
  staff $n > staff.json
  run 0 staff.json list
  [ "$(wc -l < out)" -eq $n ] || bad "$(wc -l < out) lines for $n employees"
  run 0 staff.json add 100 New dev 5
  [ "$(tail -n 1 out | wc -c)" -eq 0 ] || bad "add prints something"
  run 0 staff.json list
  [ "$(wc -l < out)" -eq $((n + 1)) ] || bad "$(wc -l < out) lines after add to $n employees"
  run 0 staff.json find 100
  is out '100\tNew\tdev\t5\n'
done
finish
) > "$W/log.app_pages" 2>&1 &

names="$names app_new_file"
(
begin app_new_file
run 0 staff.json add 1 Ann dev 0
is staff.json '[\n  {"id": 1, "name": "Ann", "role": "dev", "salary": 0}\n]\n'
[ "$(stat -c %a staff.json)" = 600 ] || bad "mode $(stat -c %a staff.json)"
run 0 staff.json remove 1
is staff.json '[]\n'
run 0 staff.json list
is out ''
finish
) > "$W/log.app_new_file" 2>&1 &

names="$names app_update"
(
begin app_update
staff 12 > staff.json
chmod 640 staff.json
run 0 staff.json update 11 name 'A "b" \ é'
run 0 staff.json update 11 role chief
run 0 staff.json update 11 salary 999999999999999999
run 0 staff.json find 11
is out '11\tA "b" \\ é\tchief\t999999999999999999\n'
[ "$(stat -c %a staff.json)" = 640 ] || bad "mode $(stat -c %a staff.json)"
staff 12 | grep -v '"id": 11,' > left; grep -v '"id": 11,' staff.json | cmp -s - left || bad "another employee changed"
finish
) > "$W/log.app_update" 2>&1 &

names="$names app_remove"
(
begin app_remove
staff 10 > staff.json
run 0 staff.json remove 9
run 1 staff.json find 9
is err 'employee: no employee has this ID\n'
run 0 staff.json find 10
is out '10\tName 10\trole1\t100\n'
run 0 staff.json list
[ "$(wc -l < out)" -eq 9 ] || bad "$(wc -l < out) lines"
finish
) > "$W/log.app_remove" 2>&1 &

names="$names app_other_fields"
(
begin app_other_fields
printf '[{"team":{"x":[1,"]}"]},"salary":5,"id":3,"name":"\\u0041nn\\n","role":""}]' > staff.json
run 0 staff.json update 3 salary 60
is staff.json '[\n  {"team":{"x":[1,"]}"]},"salary":60,"id":3,"name":"\\u0041nn\\n","role":""}\n]\n'
run 0 staff.json find 3
is out '3\tAnn?\t\t60\n'
finish
) > "$W/log.app_other_fields" 2>&1 &

names="$names app_refused_change"
(
begin app_refused_change
staff 9 > staff.json; cp staff.json before
run 1 staff.json add 9 Ann dev 1
is err 'employee: an employee with this ID exists\n'
run 1 staff.json update 10 name Ann
run 1 staff.json remove 10
run 2 staff.json add x Ann dev 1
run 2 staff.json add 10 '' dev 1
run 2 staff.json add 10 Ann dev -1
run 2 staff.json add 10 Ann dev 1.5
"$W/employee" staff.json add 10 "$(printf 'a\377')" dev 1 2> err; [ $? = 2 ] || bad "a name that is not UTF-8 is accepted"
is err 'employee: NAME must be UTF-8 text of 1 to 1000 bytes\n'
run 2 staff.json add 10 "$(printf '%01001d' 0)" dev 1
run 2 staff.json add 10 Ann "$(printf '%0501d' 0)" 1
run 2 staff.json update 9 id 1
run 2 staff.json add 10 Ann dev
run 2 staff.json
run 2
cmp -s staff.json before || bad "the file changed"
[ ! -e staff.json.tmp ] || bad "the temporary file is left"
run 0 staff.json add 10 "$(printf '%01000d' 0)" "$(printf '%0500d' 0)" 1
run 0 staff.json find 10
finish
) > "$W/log.app_refused_change" 2>&1 &

names="$names app_bad_file"
(
begin app_bad_file
for t in '{}' '[' '[{}' '[{}]' '[1]' '[{"id":1,"name":"a","role":"b","salary":1},]' '[] x' \
  '[{"id":1,"name":"a","role":"b","salary":1.5}]' '[{"id":"1","name":"a","role":"b","salary":1}]' '[{"id":1,"name":"a","role":"b"]}'; do
  printf '%s' "$t" > staff.json; cp staff.json before
  run 3 staff.json list
  run 3 staff.json add 5 Ann dev 1
  cmp -s staff.json before || bad "the file changed: $t"
  [ ! -e staff.json.tmp ] || bad "the temporary file is left: $t"
done
staff 20 | sed '/"id": 13,/s/"salary":/"salary"/' > staff.json
run 3 staff.json find 1
is err 'employee: an object is not valid JSON (employee number 13 in FILE)\n'
printf '[{"id":1,"name":"%s","role":"b","salary":1}]' "$(printf '%01001d' 0)" > long.json
run 3 long.json list
is err 'employee: an object needs whole numbers id and salary, a name of at most 1000 bytes and a role of at most 500 (employee number 1 in FILE)\n'
run 3 none.json list
is err 'employee: cannot open FILE\n'
run 3 . list
is err 'employee: cannot read FILE\n'
finish
) > "$W/log.app_bad_file" 2>&1 &

names="$names app_long_object"
(
begin app_long_object
pad=$(printf '%04000d' 0)
printf '[{"id":1,"name":"a","role":"b","salary":1,"note":"%s"}]' "$pad" > staff.json; cp staff.json before
run 0 staff.json find 1
run 0 staff.json update 1 name "$(printf '%040d' 0)"
run 0 staff.json find 1
cp before staff.json
run 3 staff.json update 1 name "$(printf '%0100d' 0)"
is err 'employee: the changed object would have more than 4096 bytes\n'
cmp -s staff.json before || bad "the file changed"
[ ! -e staff.json.tmp ] || bad "the temporary file is left"
printf '[{"id":1,"name":"a","role":"b","salary":1,"note":"%s%s"}]' "$pad" "$pad" > staff.json
run 3 staff.json list
finish
) > "$W/log.app_long_object" 2>&1 &

names="$names app_busy"
(
begin app_busy
staff 3 > staff.json; cp staff.json before; : > staff.json.tmp
run 3 staff.json remove 1
run 0 staff.json find 1
cmp -s staff.json before || bad "the file changed"
[ -e staff.json.tmp ] || bad "the file of the other change was removed"
finish
) > "$W/log.app_busy" 2>&1 &

names="$names app_large_file"
(
begin app_large_file
staff 60000 > staff.json
[ "$(wc -c < staff.json)" -gt 2097152 ] || bad "the file is too small for this test"
run 0 staff.json find 60000
is out '60000\tName 60000\trole0\t600000\n'
run 0 staff.json update 30000 role chief
run 0 staff.json remove 59999
run 0 staff.json list
[ "$(wc -l < out)" -eq 59999 ] || bad "$(wc -l < out) lines"
[ "$(grep -c chief out)" -eq 1 ] || bad "the update is lost"
finish
) > "$W/log.app_large_file" 2>&1 &

names="$names app_long_text"
(
begin app_long_text
name1000=$(printf '%01000d' 7 | tr 7 b)
role500=$(printf '%0500d' 7 | tr 7 r)
: > staff.json
run 0 staff.json add 1 "$name1000" "$role500" 5
run 0 staff.json find 1
is out "1\t$name1000\t$role500\t5\n"
cp staff.json before
run 2 staff.json add 2 "$(printf '%01001d' 0)" dev 1
run 2 staff.json add 2 Ann "$(printf '%0501d' 0)" 1
run 0 staff.json update 1 name "$(printf '%01000d' 0)"
cp staff.json before
run 2 staff.json update 1 name "$(printf '%01001d' 0)"
is err 'employee: NAME must be UTF-8 text of 1 to 1000 bytes\n'
run 2 staff.json add 3 "$(printf '%0700d' 0 | tr 0 '\001')" dev 1
is err 'employee: NAME is too long as JSON text: at most 1024 bytes, where a quote or backslash takes 2 and a control character 6\n'
run 2 staff.json add 3 Ann "$(printf '%0200d' 0 | tr 0 '\001')" 1
is err 'employee: ROLE is too long as JSON text: at most 1024 bytes, where a quote or backslash takes 2 and a control character 6\n'
cmp -s staff.json before || bad "the file changed after a refused change"
run 0 staff.json find 1
finish
) > "$W/log.app_long_text" 2>&1 &

names="$names app_rule_add"
(
begin app_rule_add
staff 9 > staff.json
run 0 staff.json list; cp out before
run 0 staff.json add 77 'Ann "A" Lee' dev 1200
run 0 staff.json find 77
is out '77\tAnn "A" Lee\tdev\t1200\n'
run 0 staff.json list
{ cat before; printf '77\tAnn "A" Lee\tdev\t1200\n'; } | cmp -s - out || bad "add does more than put one employee at the end"
cp staff.json before
run 1 staff.json add 77 Bob ops 5
cmp -s staff.json before || bad "the refused add changed the file"
finish
) > "$W/log.app_rule_add" 2>&1 &

names="$names app_rule_same_id"
(
begin app_rule_same_id
printf '[{"id":4,"name":"a","role":"x","salary":1},{"id":5,"name":"b","role":"y","salary":2},{"id":4,"name":"c","role":"z","salary":3}]' > staff.json
run 0 staff.json find 4
is out '4\ta\tx\t1\n4\tc\tz\t3\n'
run 0 staff.json update 4 salary 9
run 0 staff.json list
is out '4\ta\tx\t9\n5\tb\ty\t2\n4\tc\tz\t9\n'
run 0 staff.json remove 4
run 0 staff.json list
is out '5\tb\ty\t2\n'
finish
) > "$W/log.app_rule_same_id" 2>&1 &

names="$names app_rule_update_one_field"
(
begin app_rule_update_one_field
staff 10 > staff.json
run 0 staff.json update 9 name Zoe
run 0 staff.json find 9
is out '9\tZoe\trole0\t90\n'
run 0 staff.json update 9 role chief
run 0 staff.json find 9
is out '9\tZoe\tchief\t90\n'
run 0 staff.json update 9 salary 0
run 0 staff.json find 9
is out '9\tZoe\tchief\t0\n'
staff 10 | grep -v '"id": 9,' > left; grep -v '"id": 9,' staff.json | cmp -s - left || bad "another employee changed"
finish
) > "$W/log.app_rule_update_one_field" 2>&1 &

names="$names app_rule_remove"
(
begin app_rule_remove
staff 9 > staff.json
run 0 staff.json list; grep -v '^8	' out > left
run 0 staff.json remove 8
run 1 staff.json find 8
is out ''
run 0 staff.json list
cmp -s out left || bad "remove changed another employee"
finish
) > "$W/log.app_rule_remove" 2>&1 &

names="$names app_rule_salary_sum"
(
begin app_rule_salary_sum
sum() { run 0 staff.json list; [ "$(awk -F '\t' '{ s += $4 } END { printf "%d", s }' out)" = "$1" ] || bad "the salaries of list have another sum than $1"; }
staff 17 > staff.json; sum 1530
run 0 staff.json add 99 Ann dev 1000; sum 2530
run 0 staff.json update 99 salary 1; sum 1531
run 0 staff.json update 99 name Eve; sum 1531
run 0 staff.json remove 17; sum 1361
finish
) > "$W/log.app_rule_salary_sum" 2>&1 &

names="$names app_rule_limits"
(
begin app_rule_limits
run 0 staff.json add 999999999999999999 Ann dev 999999999999999999
run 0 staff.json find 999999999999999999
is out '999999999999999999\tAnn\tdev\t999999999999999999\n'
run 1 staff.json find 000999999999999999
cp staff.json before
for n in 1000000000000000000 9999999999999999999 -1 +1 1.5 1e3 '' ' 1' 0x1 1a : /; do
  run 2 staff.json add "$n" Ann dev 1
  run 2 staff.json add 1 Ann dev "$n"
  run 2 staff.json update 999999999999999999 salary "$n"
  run 2 staff.json remove "$n"
done
cmp -s staff.json before || bad "the file changed"
finish
) > "$W/log.app_rule_limits" 2>&1 &

names="$names app_rule_random"
(
begin app_rule_random
for seed in 1 2 3 4; do
  python3 "$R/selfhost/tests/employee/model.py" "$W/employee" $seed > said 2>&1 || bad "$(tail -n 1 said)"
done
finish
) > "$W/log.app_rule_random" 2>&1 &

wait
pass=0; fail=0
for n in $names; do
  cat "$W/log.$n"
  if grep -qx "PASS $n" "$W/log.$n"; then pass=$((pass+1)); else fail=$((fail+1)); fi
done
echo "employee tests: pass=$pass fail=$fail"
[ $fail -eq 0 ]
