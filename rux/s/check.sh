#!/bin/sh
# Checks the S pre-compiler (rux/s/main.rux with the modules in rux/s/sp/): builds it with
# rux/build/ruxc (proof on), then runs the syntax, names, emit and run cases. Exit 0 when all pass.
#   tests/syntax/NN.sp  first error of the reader, or ok (expected output: tests/syntax/NN.expect,
#                       made from doc/s/parse.py)
#   tests/names/*.sp    the names and writes checks (invariant_unknown.sp: a name in an invariant
#                       that is not a field of its record)
#   examples/*.sp       the v1 examples: syntax and names pass
#   tests/holes/*.sp    sp holes (the ai "..." holes as JSON, line, enclosing signature and expected type):
#                       holes.sp (a return, a let and an if, escapes, an action), none.sp (no hole, []), and
#                       examples/library.sp (one hole, with its expected type text); the emit refusal of a
#                       hole is tests/emit/refuse_ai_return.sp (its line)
#   tests/emit/*.sp     emit refusals with the line (refuse_ensure_*.sp, refuse_old_record.sp: ensure
#                       without else, nested or of the wrong kind), and gcd.sp built with the proof on
#                       and run (21); refuse_require_*.sp, refuse_raises_call.sp: require without
#                       else, require outside a raising function, a call of one in an expression
#                       (the refusals are their line; refuse_cond_int.sp: an int as a condition;
#                       refuse_sum_text.sp: a sum of texts; refuse_invariant_*.sp: an invariant that calls a function,
#                       a record with one in a list or as a field, a constructor that is not a let)
#   tests/run/*.sp      emitted, built with the proof on, run; stdout and exit code match the .expect
#                       (list_nested*.sp, list_variant*.sp, lists_of_lists*.sp, lol_*.sp: nested lists;
#                       the refusals are tests/emit/refuse_row_add.sp, refuse_loop_set.sp,
#                       refuse_lol_big.sp, refuse_nested_inv.sp, refuse_variant_in.sp)
#                       (use_modules.sp: use io and use strings are accepted and run)
#                       (lines_*.sp: io.lines; limits_default.sp; opt_args.sp: read_line and int(t) as
#                       arguments; process.sp, rux_extern.sp: extern from process (tests/run/echo.py) and
#                       rux (tests/run/ext/); shop_core.sp: the core of shop.sp with its fills;
#                       money_div.sp; text_utf8.sp)
#   tests/app/          tools/app.py: its refusals, and shop.sp as a server answering shop.req
#                       (error_names.sp: a try of an action that passes an error on to its caller, and a try of
#                       a raising function with require ... else; the else names are checked by tests/names/
#                       require_not_raised.sp, try_not_callee.sp, error_names_ok.sp and try_extern.sp)
#                       (money.sp: money literals as cents, + - and comparisons, printing, a function, a
#                       record and an invariant; money_invariant_fail.sp: a money value under its invariant
#                       stops with its line, exit 63; the money refusals are tests/emit/refuse_money_*.sp)
#                       (return_try.sp: return in an action with -> type, and let x = try with else
#                       blocks: an int and a record result, a zero value on reject, a return in an else;
#                       ensure_old.sp: ensure ... else Name tested before the writes are kept, and old x;
#                       raises.sp: functions with raises and require ... else Name, a try of them in
#                       functions and main, the error passed on and the else blocks;
#                       add_full_try.sp: add at a max in an action returns Full to the try (else Full,
#                       or passed on); add_full_unhandled.sp: the Full with no else in main stops, exit 62;
#                       invariant.sp: invariants that hold, checked after a let and at an action's
#                       write-back (a count of a list field too); invariant_let_fail.sp and
#                       invariant_write_fail.sp: an invariant that fails stops with its line, exit 63;
#                       map.sp: maps of int keys (add ... at, m[k], set, increase, decrease, k in m,
#                       count, a map of bools), built with the proof on and run; map_missing.sp: a key
#                       not in the map stops with its line, exit 61; map_full.sp: the 1025th key stops
#                       with its line, exit 60; the map refusals are tests/emit/refuse_map_*.sp (a money
#                       value, a field, a for each, a read of a text key);
#                       text.sp: io.print of text literals with the escapes \" \\ \{, a bare }, #, {expr}
#                       parts (int, money, a call) and a text literal inside { } written in place, and
#                       an empty text; refuse_text_escape.sp (an escape other than the three),
#                       refuse_text_strings.sp (a call of the strings module in a { } part) are refused
#                       with their line; text_while.sp: a while loop that
#                       prints text literals with int, call and text-literal parts, and no text value;
#                       text_io.sp (stdin is text_io.stdin, read as the run's input, /dev/null when there is
#                       none): text values from literals, io.read_line and io.read_all with else and int with
#                       else, strings.length, split, join, count, text parameters and results, a text argument
#                       of an action; refusals in tests/emit/refuse_text_*.sp)
#                       (text values, run: text_let.sp (a let of a literal with { } parts, an int, money, text
#                       or call part, an escape), text_fn.sp (text parameters and results), text_slice.sp
#                       (strings.char_at and strings.slice; a bad range stops with its line, exit 60),
#                       text_eq.sp (== and != of texts), text_join.sp (strings.join, a separator with a part),
#                       text_full_let.sp (a text with a part in a loop: the 1025th text, exit 60),
#                       text_full_bytes.sp (the byte arena full, exit 60); the run example in this file
#                       makes char_at texts until the pool is full; refuse_text_cmp_int.sp: text == int)
#                       (extern_c.sp: from c functions with int parameters and results, a call from main and
#                       from a function; the refusals of from rux, from process and reject are
#                       tests/emit/refuse_extern*.sp, each with its line)
#                       (the later forms: add_full_list, bool_bind, bool_print, bools, enum_const, enums,
#                       field_checks, let_record_list, lists_index, map_and, map_copy, map_while,
#                       maps_params, maps_records, money_const, money_sum, optional, return_list,
#                       set_record, set_whole, short_circuit, text_for, unnamed_errors, limits, list_in,
#                       map_keys, parallel, remove_key, map_field, overflow_*, div_zero,
#                       rem_zero)
#   tests/doc/*.expect  doc/s/examples/NAME.sp emitted, built with the proof on and run (input NAME.stdin)
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
RUXC="$ROOT/rux/build/ruxc"
TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT
fails=0

# the generated tables must be the ones the generator makes now
if ! python3 "$HERE/tools/gen_tables.py" "$TMP/tables.rux" > /dev/null; then
  echo "FAIL tables: generator"; exit 1
fi
if ! cmp -s "$TMP/tables.rux" "$HERE/sp/tables.rux"; then
  echo "FAIL tables: sp/tables.rux is stale; run python3 rux/s/tools/gen_tables.py"; exit 1
fi
echo "ok tables: up to date"

if ! RUL_LANG="$ROOT" "$RUXC" "$HERE/main.rux" "$TMP/sp" > "$TMP/build.log" 2>&1; then
  echo "FAIL build: rux/s/main.rux"; cat "$TMP/build.log"; exit 1
fi
echo "ok build: rux/s/main.rux (proof on)"

# run a case: prints stdout+stderr and the exit code, trailing blanks removed
case_run() {
  input=$1
  shift
  { timeout 10 "$TMP/sp" "$@" < "$input" 2>&1; echo "rc=$?"; } | sed 's/[[:space:]]*$//'
}

check() {
  name=$1
  expect=$2
  input=$3
  shift 3
  if case_run "$input" "$@" | diff -u "$expect" - > "$TMP/diff" 2>&1; then
    echo "ok $name"
  else
    echo "FAIL $name"
    cat "$TMP/diff"
    fails=$((fails + 1))
  fi
}

for f in "$HERE"/tests/syntax/*.sp; do
  check "syntax $(basename "$f")" "${f%.sp}.expect" "$f" tree
done

for f in "$HERE"/tests/names/*.sp; do
  check "names $(basename "$f")" "${f%.sp}.expect" "$f"
done

for f in "$HERE"/examples/*.sp; do
  check "example $(basename "$f") syntax and names" "$HERE/tests/examples/ok.expect" "$f"
done

for f in "$HERE"/tests/holes/*.sp; do
  check "holes $(basename "$f")" "${f%.sp}.expect" "$f" holes
done
check "holes library.sp" "$HERE/tests/holes/library.expect" "$HERE/examples/library.sp" holes
# an ai do hole is listed with the places it may write
check "holes shop.sp" "$HERE/tests/holes/shop.expect" "$ROOT/doc/s/examples/shop.sp" holes

for f in "$HERE"/tests/emit/refuse_*.sp; do
  check "emit refuses $(basename "$f")" "${f%.sp}.expect" "$f" emit
done
check "emit refuses library.sp (use)" "$HERE/tests/emit/refuse_library.expect" "$HERE/tests/emit/library.sp" emit

# gcd.sp: the emitted Rux builds with the proof on and prints 21
if timeout 10 "$TMP/sp" emit < "$HERE/examples/gcd.sp" > "$TMP/gcd.rux" 2> "$TMP/gcd.err" \
   && RUL_LANG="$ROOT" "$RUXC" "$TMP/gcd.rux" "$TMP/gcd" > "$TMP/gcd.log" 2>&1; then
  { timeout 10 "$TMP/gcd" 2>&1; echo "rc=$?"; } | sed 's/[[:space:]]*$//' > "$TMP/gcd.out"
  if diff -u "$HERE/tests/emit/gcd_run.expect" "$TMP/gcd.out" > "$TMP/diff" 2>&1; then
    echo "ok run: gcd.sp emits, builds with the proof on, prints 21"
  else
    echo "FAIL run: gcd.sp"; cat "$TMP/diff"; fails=$((fails + 1))
  fi
else
  echo "FAIL run: gcd.sp does not emit or build"; cat "$TMP/gcd.err" "$TMP/gcd.log" 2>/dev/null; fails=$((fails + 1))
fi

# tests/run/*.sp: emitted, built with the proof on, run; the output and exit code are the .expect
# (io.lines paths are from the repository root)
cd "$ROOT"
# the Rux modules of from rux externs are found beside the emitted programs
mkdir -p "$TMP/ext"
cp "$ROOT"/doc/s/examples/ext/*.rux "$HERE"/tests/run/ext/*.rux "$TMP/ext/"
for f in "$HERE"/tests/run/*.sp; do
  name=$(basename "$f" .sp)
  if timeout 10 "$TMP/sp" emit < "$f" > "$TMP/$name.rux" 2> "$TMP/$name.err" \
     && RUL_LANG="$ROOT" "$RUXC" "$TMP/$name.rux" "$TMP/$name.bin" > "$TMP/$name.log" 2>&1; then
    input=/dev/null
    [ -f "${f%.sp}.stdin" ] && input="${f%.sp}.stdin"
    { timeout 10 "$TMP/$name.bin" < "$input" 2>&1; echo "rc=$?"; } | sed 's/[[:space:]]*$//' > "$TMP/$name.out"
    if diff -u "${f%.sp}.expect" "$TMP/$name.out" > "$TMP/diff" 2>&1; then
      echo "ok run: $name"
    else
      echo "FAIL run: $name"; cat "$TMP/diff"; fails=$((fails + 1))
    fi
  else
    echo "FAIL run: $name does not emit or build"; cat "$TMP/$name.err" "$TMP/$name.log" 2>/dev/null
    fails=$((fails + 1))
  fi
done

# doc/s/examples that emit: built with the proof on and run; tests/doc/NAME.stdin is the input,
# tests/doc/NAME.expect the output and exit code
for f in "$HERE"/tests/doc/*.expect; do
  name=$(basename "$f" .expect)
  # an example with ai holes has its fills beside it (NAME.fill)
  cat "$ROOT/doc/s/examples/$name.sp" > "$TMP/$name.sp"
  [ -f "$ROOT/doc/s/examples/$name.fill" ] && cat "$ROOT/doc/s/examples/$name.fill" >> "$TMP/$name.sp"
  if timeout 10 "$TMP/sp" emit < "$TMP/$name.sp" > "$TMP/$name.rux" 2> "$TMP/$name.err" \
     && RUL_LANG="$ROOT" "$RUXC" "$TMP/$name.rux" "$TMP/$name.bin" > "$TMP/$name.log" 2>&1; then
    input=/dev/null
    [ -f "${f%.expect}.stdin" ] && input="${f%.expect}.stdin"
    # run beside the example: a from process command is relative to it
    (cd "$ROOT/doc/s/examples" && { timeout 10 "$TMP/$name.bin" < "$input" 2>&1; echo "rc=$?"; }) | sed 's/[[:space:]]*$//' > "$TMP/$name.out"
    if diff -u "$f" "$TMP/$name.out" > "$TMP/diff" 2>&1; then
      echo "ok run: doc/s/examples/$name.sp"
    else
      echo "FAIL run: doc/s/examples/$name.sp"; cat "$TMP/diff"; fails=$((fails + 1))
    fi
  else
    echo "FAIL run: doc/s/examples/$name.sp does not emit or build"; cat "$TMP/$name.err" "$TMP/$name.log" 2>/dev/null
    fails=$((fails + 1))
  fi
done

# run example of the text pool (inline): strings.char_at makes one text per pass, and the 1025th
# stops the program with the line of the call (exit 60); the pool's limit is 1024 texts
cat > "$TMP/arena.sp" <<'EOF'
use io

main
    let t = "abc"
    let i = 0
    while i < 2000
        let c = strings.char_at(t, 1)
        increase i by 1
    io.print("done")
EOF
printf 'line 7: limit 1024 reached\nrc=60\n' > "$TMP/arena.expect"
if timeout 10 "$TMP/sp" emit < "$TMP/arena.sp" > "$TMP/arena.rux" 2> "$TMP/arena.err" \
   && RUL_LANG="$ROOT" "$RUXC" "$TMP/arena.rux" "$TMP/arena.bin" > "$TMP/arena.log" 2>&1; then
  { timeout 10 "$TMP/arena.bin" < /dev/null 2>&1; echo "rc=$?"; } | sed 's/[[:space:]]*$//' > "$TMP/arena.out"
  if diff -u "$TMP/arena.expect" "$TMP/arena.out" > "$TMP/diff" 2>&1; then
    echo "ok run: text pool full (strings.char_at in a loop)"
  else
    echo "FAIL run: text pool full"; cat "$TMP/diff"; fails=$((fails + 1))
  fi
else
  echo "FAIL run: text pool full does not emit or build"; cat "$TMP/arena.err" "$TMP/arena.log" 2>/dev/null
  fails=$((fails + 1))
fi

# run example of text in record fields and lists: a text field of a record is added to a list of text
# on each pass; the 1025th add stops with the line of the add (exit 60); a list without max reserves 1024
cat > "$TMP/textlist.sp" <<'EOF'
use io

type Pair = record
    key: text
    val: int

main
    let p = Pair("a", 1)
    let xs = list of text
    let i = 0
    while i < 1100
        add p.key to xs
        increase i by 1
    io.print("done")
EOF
printf 'line 12: limit 1024 reached\nrc=60\n' > "$TMP/textlist.expect"
if timeout 10 "$TMP/sp" emit < "$TMP/textlist.sp" > "$TMP/textlist.rux" 2> "$TMP/textlist.err" \
   && RUL_LANG="$ROOT" "$RUXC" "$TMP/textlist.rux" "$TMP/textlist.bin" > "$TMP/textlist.log" 2>&1; then
  { timeout 10 "$TMP/textlist.bin" < /dev/null 2>&1; echo "rc=$?"; } | sed 's/[[:space:]]*$//' > "$TMP/textlist.out"
  if diff -u "$TMP/textlist.expect" "$TMP/textlist.out" > "$TMP/diff" 2>&1; then
    echo "ok run: text field in a list of text (add past 1024 stops with its line)"
  else
    echo "FAIL run: text field in a list of text"; cat "$TMP/diff"; fails=$((fails + 1))
  fi
else
  echo "FAIL run: text field in a list of text does not emit or build"; cat "$TMP/textlist.err" "$TMP/textlist.log" 2>/dev/null
  fails=$((fails + 1))
fi

# the app layer: tools/app.py builds shop.sp as the trial server; tests/app/shop.req is sent to it
for f in "$HERE"/tests/app/refuse_*.sp; do
  { (cd "$HERE/tests/app" && timeout 60 python3 ../../tools/app.py "$(basename "$f")" 2>&1); echo "rc=$?"; } > "$TMP/app.out"
  if diff -u "${f%.sp}.expect" "$TMP/app.out" > "$TMP/diff" 2>&1; then
    echo "ok app refuses $(basename "$f")"
  else
    echo "FAIL app refuses $(basename "$f")"; cat "$TMP/diff"; fails=$((fails + 1))
  fi
done
timeout 600 python3 "$HERE/tests/app/serve.py" "$ROOT/doc/s/examples/shop.sp" "$HERE/tests/app/shop.req" > "$TMP/shop_server.out" 2>&1
if diff -u "$HERE/tests/app/shop.expect" "$TMP/shop_server.out" > "$TMP/diff" 2>&1; then
  echo "ok app: shop.sp serves its endpoints (roles, login, limit, errors)"
else
  echo "FAIL app: shop server"; cat "$TMP/diff"; fails=$((fails + 1))
fi

if [ "$fails" -eq 0 ]; then
  echo "all passed"
  exit 0
fi
echo "$fails failed"
exit 1
