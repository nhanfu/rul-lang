# S language v2 (draft), files end in .sp

One idea per line. A line starts with a keyword, or is a call or an assignment. Indentation makes blocks.
`#` starts a comment. English appears only in quotes, after `ai`, `tune`, `hint` or `note`.
A file with no `ai` is meant to be compiled and run without any AI.

## Top level

    use name ["from" "path"]
    const name = expr
    type Name = record            fields below:  name: type [max N] [check expr]
                                  and  invariant expr  (across fields; see Meaning)
    type Name = A(x: t) | B | C
    [public] function name(params) -> type [raises Name, Name]
    [public] action name(params) [-> type]  with: changes, note, hint, tune, statements, ensure
    extern function name(params) -> type      code in another language, see below
    main
    limits                        lines:  Type.field max N [bytes]  |  default (text|list|map) max N
    rewrite name / role Name / allow Name to name [if expr] / every ... / endpoint VERB /path runs call
    fill "text of a hole"          the code written for the `ai` or `ai do` hole with that text, indented below

## Calling other languages

One boundary per level, and every call out is declared. An undeclared outside function cannot be called.

    extern function name(params) -> type
        from c "libm.so.6"              a C ABI library: C, C++, Rust, Zig, Go built as one
        from process "python3 risk.py"  any language: arguments and result go as JSON over pipes
        from rux "module.name"          a Rux function
        reject Name                     an error the call can give; callers handle it with try
        timeout 2 seconds               (process) after it the call rejects Timeout
        ensure result >= 0              checked at run time: outside results are not trusted

- Exactly one `from` line.
- Data is copied across the boundary; no pointers are shared. Who allocates owns.
- `process`: one JSON object per line. Request `{"fn": name, "args": [..]}`, reply `{"ok": value}` or
  `{"error": Name}`. An unreadable reply or an ended process rejects `Unavailable`, so the program goes on.
  `Timeout` and `Unavailable` need no `reject` line.
- `c`: the call is direct and fast, and a fault in the library can crash the program.
- Nothing outside is proved. `ensure` is what guards the result.
- Order of work: `process` first, then `c`, then generating `extern` lines from C headers.

## Types

    int  float  bool  text  money  Name  Name?  list of T  map of K to V   (each may carry max N)

A union is declared at top level (`type Name = A | B`) and a field or parameter names it. There is no
inline union: `status: Draft | Paid` is a syntax error.

`list of T` and `map of K to V` as an expression give an empty collection of that type (`let t = list of Task`).

A text is in quotes. `{expr}` in a text is the value of expr, written into the text. `\"`, `\\` and `\{`
are escapes. A quote inside `{ }` starts a text of its own, so `"{stock["A1"].qty}"` is one text. A `#`
inside a text is not a comment.

A decimal literal with exactly two places is a `money` value: `2.50`. Other decimals are not in the
language yet (`float` has no literal).

## Statements

    let name = expr                 let name = expr else <block or one statement>
    let name = try call             then the  else Name  blocks of a try (below); name is set on success
    set place = expr                increase / decrease place by expr
    add x to place ["at" key]       remove x from place
    while expr                      stop / skip
    for each x in expr [where expr] [in parallel]
    if expr / else                  match expr  with arms:  case Variant(a, b)
    else if expr                    on one line, same indentation as the first if; only the first true branch runs
    require expr [else none|Name]   reject Name if expr      (no else: an unnamed error)
    try call                        followed by  else Name  blocks, or  else <statement>
    return expr
    ai do "..." [using names] [changes places]      reject names it may raise go on indented lines
    tune "..."                      first lines of a function or action: how to make it better, not what it does
    test lines: example / keeps (text read by the library that owns the thing under test)

## Standard library

Module functions are written `module.name(...)`; `count`, `keys`, `values` and `int` are plain names.
The modules are `io` and `strings`. `text` is only a type name, so `text.split` is not a call.

Decisions of the compiler (rux/s/README.md, "Text values"; the program's text pool is fixed-size):
`strings.length`, `strings.char_at` and `strings.slice` count bytes, so a multi-byte character counts as its bytes;
a bad index or range stops with its line (exit 60); `strings.split` with an empty
`sep` gives one part, the whole text; `int(t)` takes digits with an optional leading `-` and no value past
9223372036854775807; `io.read_line()` and `int(t)` are used only as `let x = ... else <block>`, and the
block must end with `return` or `stop`; a text made past the pool's limits stops with its line (exit 60).

    strings.length(t) -> int            characters in t
    strings.split(t, sep) -> list of text
    strings.join(parts, sep) -> text    parts: list of text
    strings.char_at(t, i) -> text       one character; i outside 0 .. length-1 stops the program
    strings.slice(t, from, to) -> text  characters from ..< to; a bad range stops the program
    count(c) -> int                  items in a list or entries in a map
    keys(m) -> list of K             values(m) -> list of V
    int(t) -> int?                   none when t is not a whole number
    io.print(t)                      writes t and a newline
    io.read_line() -> text?          the next line without its newline; none at end of file
    io.read_all() -> text

## Meaning

- Loops and recursion are unbounded. The compiler adds what Rux needs to accept them.
- No `max`: the value has no limit in the language. The machine's limit stops the program with a message
  naming the line. (Today's Rux arenas are fixed size, so the compiler has to reserve a size and print it.)
- `max` is a rule: going past it rejects with `Full`. A field may have it beside the field or in
  `limits`, never both.
- A function that raises lists the names in `raises`; its `require expr else Name` gives one of them, and
  callers handle it with `try` (the same `else Name` blocks as an action). The names of `require` must be
  in `raises`, and each `else Name` of a `try` must be an error of its callee (rux/s/README.md, "Error names").
- `ensure expr else Name` (in an action) is tested on the new values, before they are kept: if it is false
  the action rejects with Name and writes nothing. `old x` is the value before the action. An extern's
  `ensure` that fails rejects with `Unavailable`.
- `invariant expr` names the fields of its record (or `count` of a list field). It must hold after each
  construction of the record (a `let` of it) and after each action's writes are committed: the caller's
  `try` writes them back, and each record written that way is checked then. An action is all or nothing, so
  it may break the invariant between its own writes. If it does not hold, the program stops with
  `line N: invariant failed`, N the line of the invariant (exit 63).
- What the Rux compiler does where the draft above does not say (rux/s/README.md; not yet decided for the
  language): `check expr` on a field (`value` is the field) stops the program when it does not hold, as
  `invariant` does; a function `-> T?` returns a value or `none` and is taken by `let x = f(...) else`;
  `require` or `ensure` with no `else` gives an unnamed error that a plain `else` takes; `and` and `or` take
  the right side only when needed; a condition is a `bool`, and a bool in a text is `true` or `false`;
  `any x in xs: expr`, `all x in xs: expr`, `sum expr for x in xs`, `a in b` (a key, an item, a part of a
  text) and `xs.from(i)`; `remove k from m` removes the key; `keys` and `values` keep the order the keys
  were added; `for each ... in parallel` runs in order; a list of lists holds words, 4096 at most, and
  `xs[i]` read is a copy of the row; a `for each` variable that is a number, text, bool, variant or row
  cannot be written yet (a record item can).
- A record is copied on assignment. Only places listed in `changes` can be written by an action.
- An action with `-> type` gives the value of its `return expr`; `let name = try call` takes that value.
  The `else` blocks of such a let must end with `return` or `stop`, so the name is set when the code
  after the let runs (not checked yet).
- `for each x in list` binds `x` to the item, not a copy: `set x.field = v` writes the list (the
  list must be in `changes`).
- All `reject` and `require` run before the first write; an action is all or nothing.
- Errors come from `reject`, `require ... else Name`, `ensure ... else Name` and `Full` (a list at its max).
  The caller must handle them with `try`, or they pass to its caller (see Standard library for stops).
  No exceptions, no null.
- Integer overflow stops the program. So does an index outside a list (`xs[i]`, `text.char_at`) and a map
  key that is not there (`stock[sku]`); the message names the line, as for overflow. `increase` of a
  missing key in a map of ints makes the key instead, starting at the amount.
- `money / int` is money, cut toward zero to whole cents. Money is not multiplied or divided by money.
- `ai` decides a result. `tune` never does: the code generated from the statements is the reference.
  The AI's version of a tuned unit is kept only if it gives the same results, errors and writes as the
  reference on the tests and on random inputs, is proved like any code, and measures better.
  Otherwise the reference is used and the compiler says so. Tests can miss a difference.
  A unit with `tune` may not have a `hint` that asks for another result. Without an AI it builds as written.
- `ai` is filled at compile time and the result kept; a model is never called at run time.
  An unfilled hole is a compile error. A fill is a `fill "text"` block at the top level, checked and
  compiled like the code around the hole; a fill of `ai do` writes only its locals and the hole's `changes`.

## Lists without loops (read and checked; the compiler does not write them yet)

    [e for x in xs where c]          a new list: e for each x of xs that c holds for; more `for` clauses nest
    first x in xs where c            the first such x, or none (take it with `let ... else`)
    range(n)                         the numbers 0 to n - 1
    dedup(xs)                        xs without its repeated items
    a & b                            the items of a, then those of b
    statement for x in xs where c    the statement done once for each x, in order (a call, try, add, remove)
