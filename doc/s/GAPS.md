# S v2 gaps (from examples/)

Six programs: inventory, transfer, todo, matrix, tokenizer, jobqueue.
parse.py results: matrix, todo, tokenizer, transfer pass. inventory and jobqueue fail (gaps 1 and 2).

## Reader rejects what the draft seems to allow

1. **Money literal.** `add Item("A1", "Bolt", 10, 2.50) to stock` fails: `expected a name, got 50` (inventory.sp:28).
   Proposed: a decimal literal with two places is `money`: `2.50`, lexed as `\d+\.\d{2}`.

2. **`else if`.** (RESOLVED: added to v2) `else if j.attempts < 3` fails: `extra j` (jobqueue.sp:48). LANGUAGE has only `if` / `else`.
   Proposed: `else if expr` as sugar for `else` followed by a nested `if`.

## Not expressible yet

3. **Action results.** An action cannot return a value, so `sell` cannot give the total for a receipt.
   `let total = try sell(stock, SKU, 3)` is rejected (`extra sell`). Shown in no example for this reason.
   Proposed: `action sell(...) -> money` and `let total = try sell(...)` with the same `else Name` blocks.

4. **Typed empty collection in an expression.** `let t = list of Task` is rejected (`extra of`); only `map of` works.
   I used `let tasks = []`, which carries no element type. Proposed: allow `list of T` like `map of K to V`.

5. **Updating a list element.** `for each t in tasks where t.id == id` then `set t.done = true` (todo.sp, jobqueue.sp).
   LANGUAGE says a record is copied on assignment, so it is unclear whether `t` writes into `tasks`.
   Proposed: `update tasks where t.id == id` followed by `set t.done = true` (rejected today: `extra tasks`).

6. **Cross-field invariant.** `check` sees only `value`; matrix needs `count(cells) == rows * cols`.
   Proposed: a record line `invariant expr` (rejected today: `expected :, got count`).

7. **Functions cannot raise.** `require ... else` needs a name, but a function has no signature for the names it may raise.
   Proposed: `function f(...) -> T raises BadIndex, Empty`.

## Unclear meaning

8. **Unhandled errors and `Full`.** `add` into a list at `max` raises `Full` implicitly, and `try` may name only some errors.
   Is an unnamed error a compile error, or does it pass to the caller? Is `Full` in the action's raise list?
   Proposed: the compiler lists every raised name, including `Full`, in the action signature; a `try` must handle each one or re-raise it.

9. **`ensure` after writes.** `ensure accounts[t.from].balance >= 0` runs after `decrease`, but the rule is "all or nothing"
   and "all reject and require run before the first write". If `ensure` fails, is the write rolled back?
   Proposed: `ensure` runs after writes and a failure undoes them, or `ensure` is only allowed before the first write, using `old`.

10. **Index and key out of range.** `m.cells[r * m.cols + c]` and `stock[sku]` with a missing key are not stated.
    LANGUAGE says only that integer overflow stops the program.
    Proposed: the same as overflow: stop the program with a message naming the line.

11. **Standard library.** `text.split`, `text.join`, `text.length`, `text.char_at`, `text.slice`, `io.read_line`,
    `io.read_all`, `io.print`, `int(...)`, `count`, `keys`, `values` are used but not defined.
    `int("abc")` and `io.read_line()` at end of file have no stated result.
    Proposed: a stdlib section listing signatures, and `int(text) -> int?`, `io.read_line() -> text?`.

12. **String interpolation and escapes.** `"only {stock[SKU].qty} left"` is used, but LANGUAGE does not define `{}`.
    The tokenizer takes `"[^"]*"`, so `"{stock["A1"]}"` and `\"` cannot be written.
    Proposed: `{expr}` interpolation in strings, and `\"` and `\\` escapes.

13. **Type name and module share a name.** `use text` and the type `text` are both used in todo.sp and tokenizer.sp,
    so the name is overloaded. A field `text: text` also parses (checked), which hides the clash. Proposed: reserve `text`
    as a module name, or rename the module to `strings`.

14. **Inline union in a field.** parse.py accepts `state: Queued | Running` in a record field, but LANGUAGE only has
    `type Name = A | B` at top level. Proposed: keep only the top-level form (examples use it), or document the field form.
