# S v2 gaps (from examples/)

Status: **fixed (spec, reader, names, compiler)** lists the parts that are done; **open** names the part
still missing and why. spec = LANGUAGE.md; reader = doc/s/parse.py and rux/s/sp/read.rux; names = the
name pass (rux/s/sp/check.rux); compiler = rux/s/sp/emit.rux. A form the compiler cannot write is refused
with its line, never dropped.

Status of the examples: all nine in doc/s/examples/ pass `python3 -B doc/s/parse.py`. The pre-compiler
checks (`RUL_LANG=$PWD bash rux/s/check.sh`) pass, including the v1 copies in rux/s/examples/.

## Reader rejects what the draft seems to allow

1. **Money literal.** `2.50` is a `money` value (inventory.sp). Status: **fixed (spec, reader, compiler)**:
   a literal is its cents, `+`, `-`, the comparisons, printing and the money locals, parameters, fields and
   function results are emitted (run test `money`). Refused with their line: `*`, `/`, `%`, a plain int next
   to money (except `0`), a list of money, a money constant, a money action result (rux/s/README.md).

2. **`else if`.** Status: **fixed (spec, reader, names, compiler)**. Emitted as a nested else block, so
   the condition is tested only after the branches before it failed (jobqueue.sp, run test `elseif`).

## Not expressible yet

3. **Action results.** `action sell(...) -> money`, `return` in the action, and `let total = try sell(...)`
   with `else Name` lines below it. Status: **fixed (spec, reader, names, compiler for int and record
   results)**: `return` and `let = try` are emitted (run test `return_try`). A money or list result is still
   refused with its line, so inventory.sp is not emitted yet (its `-> money` results and `*`).

4. **Typed empty collection.** `let t = list of Task`. Status: **fixed (spec, reader, names, compiler)**.

5. **Updating a list element.** `for each t in tasks where ...` then `set t.done = true`. Status: **fixed
   (spec, compiler)**: no new syntax; LANGUAGE says the loop variable is the item, so `set` writes the list
   (run test `recordlists`).

6. **Cross-field invariant.** `invariant expr` is a record line; matrix.sp uses `invariant count(cells) ==
   rows * cols`. Status: **fixed (spec, reader, names, compiler)**: the names are the record's fields, checked
   after each `let` of the record and at each action's write-back (run tests `invariant`, `invariant_let_fail`,
   `invariant_write_fail`). Refused with their line: a call in it, a record with one in a list or as a field,
   a constructor that is not a `let`. matrix.sp itself is not emitted: its fields have `check` clauses, which are not written yet
   (`line 4: not supported yet: rows`).

7. **Functions cannot raise.** `function f(...) -> T raises A, B`; matrix.sp: `get` and `row_sum` raise
   `BadIndex`. Status: **fixed (spec, reader, compiler)**: a raising function is emitted as an action with no
   changes; `require ... else Name` returns its code; callers take it with `try` (run test `raises`). Refused
   with their line: `require` without `else`, `require` outside a raising function, and a call of a raising
   function that is not a `try` (rux/s/README.md says why). **Names: fixed**: the names of `require ... else`
   must be in `raises` (`tests/names/require_not_raised.sp`).

## Unclear meaning

8. **Unhandled errors and `Full`.** Rule: an error with no `else` block passes to the caller; `Full` is the
   error of `add` into a list at its `max`. Status: **fixed (spec)**. Emit: `add` at a full list inside an action returns `Full` to the
   caller's `try` (`else Full`, or it passes on); in `main` nothing can take it, so it stops with
   `line N: Full`, exit 60 (`stop_full`). An action that changes a list and adds at a max is refused
   with its line (rux/s/README.md says why). **Names: fixed**: an `else Name` of a try must be an error of
   its callee (`tests/names/try_not_callee.sp`); with an extern in the file it is refused (`try_extern.sp`,
   rux/s/README.md, "Error names").

9. **`ensure` after writes.** Rule: `ensure expr else Name` is tested on the new values, before they are
   kept; if false the action rejects with Name and writes nothing (all or nothing). An extern's failed
   `ensure` rejects `Unavailable`. Status: **fixed (spec, reader, names, emit for `ensure ... else Name` at
   the top level of an action, and `old x` of an int or bool field path)**. Still refused with its line:
   `ensure` without `else`, nested in a block, or in a function (rux/s/README.md says why).

10. **Index and key out of range.** Rule: stop with a message naming the line, as for overflow. Status:
    **fixed (spec); compiler: maps**: a read or a write of a map key that is not there stops with its line
    (exit 61, `tests/run/map_missing.sp`; rux/s/README.md, "Maps"). Lists: not verified in the emitter (list
    reads are refused in emit).

11. **Standard library.** Signatures are in LANGUAGE (`strings.*`, `io.*`, `count`, `keys`, `values`,
    `int(t) -> int?`, `io.read_line() -> text?`). Status: **fixed (spec, names: the modules are
    builtins, compiler: emit)** for `strings.length`, `strings.split`, `strings.join`, `io.read_all`, `count`
    of a split, and `int(t)` and `io.read_line()` as the value of a `let ... else`: the text pool of the
    program (rux/s/README.md, "Text values"). Open: `keys`, `values`, maps with text keys (refused with their line; rux/s/README.md, "Maps"), `strings.char_at` and
    `strings.slice` (refused with their line), and an optional with no `else` (refused).

12. **String interpolation and escapes.** `{expr}` in a text; `\"`, `\\`, `\{`; a quote inside `{ }` starts
    a nested text; `#` in a text is not a comment. Status: **fixed (spec, reader, names, compiler)** for
    `io.print` of a text literal and of a text value (run tests `text`, `text_io`, refusals `refuse_text_*`):
    the escapes, `{ }` parts, a literal inside `{ }`. A text literal used as a value takes the three escapes
    only; a `{ }` part in a value is refused (rux/s/README.md says why). A `bool` part prints its number (open).

13. **Type name and module share a name.** Decision: the module is `strings`; `text` is only a type.
    Status: **fixed (spec, reader, names, examples)**: todo, library, tokenizer and words use `strings`.

14. **Inline union in a field.** Decision: a union is declared at top level (`type Name = A | B`) and a
    field or parameter names it. Status: **fixed (spec, reader)**: `status: Draft | Paid` is a syntax error
    (`extra |`). shop.sp (both copies) declares `OrderStatus` at top level.

## Syntax decisions (approved 31/12)

- Money: only a decimal with exactly two places (`2.50`) is a literal.
- `else if` nests the rest of the chain inside the else block, so its condition is hoisted there.
- `let x = try call` takes its `else Name` lines below it, as a try statement does. Its else blocks should
  end with `return` or `stop`; that is not checked yet.
- Actions take `-> type`; the value is the `return` expression.
- `invariant` stops the program when it fails (a bug, not a reject); it is checked after construction (a
  `let`) and when an action's writes are committed (at the caller's `try`).
- `raises A, B` follows the return type of a function. Actions get their error names from `reject` and
  `ensure ... else` lines, not from `raises`.
- `ensure expr else Name` is new. Without `else` the failure is unnamed and passes to the caller.
- An unhandled error passes to the caller of an action; in a function or main it stops (exit 62).
- Stops, not errors: index out of range, missing map key, a bad text range, overflow.
- Standard library: `strings.length`, `strings.split`, `strings.join`, `strings.char_at`, `strings.slice`,
  `count`, `keys`, `values`, `int`, `io.print`, `io.read_line`, `io.read_all`.
- `int(t)` and `io.read_line()` give `none` (not an error) on bad input and at end of file.
- Module rename `text` -> `strings`; the type name `text` stays.
- Inline unions are removed, not just unused: `|` after a type is only in `type Name = A | B`.
- `text.split(...)` is no longer valid (a type name is not a module); use `strings.split(...)`.
