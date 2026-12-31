# S language v2 (draft), files end in .sp

One idea per line. A line starts with a keyword, or is a call or an assignment. Indentation makes blocks.
`#` starts a comment. English appears only in quotes, after `ai`, `tune`, `hint` or `note`.
A file with no `ai` is meant to be compiled and run without any AI.

## Top level

    use name ["from" "path"]
    const name = expr
    type Name = record            fields below:  name: type [max N] [check expr]
    type Name = A(x: t) | B | C
    [public] function name(params) -> type
    [public] action name(params)  with: changes, note, hint, tune, statements, ensure
    extern function name(params) -> type      code in another language, see below
    main
    limits                        lines:  Type.field max N [bytes]  |  default (text|list|map) max N
    rewrite name / role Name / allow Name to name [if expr] / every ... / endpoint VERB /path runs call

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

## Statements

    let name = expr                 let name = expr else <block or one statement>
    set place = expr                increase / decrease place by expr
    add x to place ["at" key]       remove x from place
    while expr                      stop / skip
    for each x in expr [where expr] [in parallel]
    if expr / else                  match expr  with arms:  case Variant(a, b)
    else if expr                    on one line, same indentation as the first if; only the first true branch runs
    require expr [else none|Name]   reject Name if expr
    try call                        followed by  else Name  blocks, or  else <statement>
    return expr
    ai do "..." [using names] [changes places]      reject names it may raise go on indented lines
    tune "..."                      first lines of a function or action: how to make it better, not what it does
    test lines: example / keeps (text read by the library that owns the thing under test)

## Meaning

- Loops and recursion are unbounded. The compiler adds what Rux needs to accept them.
- No `max`: the value has no limit in the language. The machine's limit stops the program with a message
  naming the line. (Today's Rux arenas are fixed size, so the compiler has to reserve a size and print it.)
- `max` is a rule: going past it rejects with `Full`. A field may have it beside the field or in
  `limits`, never both.
- A record is copied on assignment. Only places listed in `changes` can be written by an action.
- All `reject` and `require` run before the first write; an action is all or nothing.
- Errors come only from `reject`; the caller must handle them with `try`. No exceptions, no null.
- Integer overflow stops the program.
- `ai` decides a result. `tune` never does: the code generated from the statements is the reference.
  The AI's version of a tuned unit is kept only if it gives the same results, errors and writes as the
  reference on the tests and on random inputs, is proved like any code, and measures better.
  Otherwise the reference is used and the compiler says so. Tests can miss a difference.
  A unit with `tune` may not have a `hint` that asks for another result. Without an AI it builds as written.
- `ai` is filled at compile time and the result kept; a model is never called at run time.
  An unfilled hole is a compile error.
