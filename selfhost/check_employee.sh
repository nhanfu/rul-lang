#!/bin/sh
R=$(cd "$(dirname "$0")/.." && pwd)
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT
pass=0; fail=0; name=; ok=1
begin() { name=$1; ok=1; rm -rf "$W/t"; mkdir "$W/t"; cd "$W/t" || exit 1; }
bad() { echo "FAIL $name: $1"; ok=0; }
finish() { if [ $ok = 1 ]; then echo "PASS $name"; pass=$((pass+1)); else fail=$((fail+1)); fi; }
run() { want=$1; shift; timeout 60 "$W/employee" "$@" < /dev/null > out 2> err; code=$?; [ "$code" = "$want" ] || bad "exit $code, not $want: employee $* ($(head -n 1 err))"; }
is() { printf "$2" > want; cmp -s "$1" want || bad "$1 differs: $(head -n 2 "$1" | tr '\n' ' ')"; }
staff() {
  awk -v n="$1" 'BEGIN { print "["; for (i = 1; i <= n; i++) printf "  {\"id\": %d, \"name\": \"Name %d\", \"role\": \"role%d\", \"salary\": %d}%s\n", i, i, i % 3, i * 10, i < n ? "," : ""; print "]" }'
}
"$R/selfhost/build/rulc" "$R/examples/employee/employee.rux" "$W/employee" 2> "$W/build.err" || echo "the app does not build: $(head -n 1 "$W/build.err")"

begin app_add_list
: > staff.json
run 0 staff.json add 7 "Ann Lee" dev 1200
run 0 staff.json list
is out '7\tAnn Lee\tdev\t1200\n'
is err ''
finish

begin app_paged_find
staff 20 > staff.json
run 0 staff.json find 9
is out '9\tName 9\trole0\t90\n'
run 0 staff.json find 20
is out '20\tName 20\trole2\t200\n'
finish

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

begin app_new_file
run 0 staff.json add 1 Ann dev 0
is staff.json '[\n  {"id": 1, "name": "Ann", "role": "dev", "salary": 0}\n]\n'
[ "$(stat -c %a staff.json)" = 600 ] || bad "mode $(stat -c %a staff.json)"
run 0 staff.json remove 1
is staff.json '[]\n'
run 0 staff.json list
is out ''
finish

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

begin app_other_fields
printf '[{"team":{"x":[1,"]}"]},"salary":5,"id":3,"name":"\\u0041nn\\n","role":""}]' > staff.json
run 0 staff.json update 3 salary 60
is staff.json '[\n  {"team":{"x":[1,"]}"]},"salary":60,"id":3,"name":"\\u0041nn\\n","role":""}\n]\n'
run 0 staff.json find 3
is out '3\tAnn?\t\t60\n'
finish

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
run 3 none.json list
is err 'employee: cannot open FILE\n'
run 3 . list
is err 'employee: cannot read FILE\n'
finish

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

begin app_busy
staff 3 > staff.json; cp staff.json before; : > staff.json.tmp
run 3 staff.json remove 1
run 0 staff.json find 1
cmp -s staff.json before || bad "the file changed"
[ -e staff.json.tmp ] || bad "the file of the other change was removed"
finish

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
is err 'employee: NAME must be UTF-8 text of 1 to 1000 bytes\n'
cmp -s staff.json before || bad "the file changed after a refused change"
run 0 staff.json find 1
finish

echo "employee tests: pass=$pass fail=$fail"
[ $fail -eq 0 ]
