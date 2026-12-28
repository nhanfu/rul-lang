# Rux: a readable source language that compiles to `.rul`

Status (2026-12-28): implemented. Rux is the source language of the compiler itself (`rux/rux.rux` and `rux/rx/`); its tests are in
`rux/tests/rux` (`rul test`). The text below is the first design; what the language is today is in `rux-guide.md`, the coverage
of the Rul features in `highlevel-coverage.md`.

## Goal

Make selfhost code easy to review. A reviewer should read the intent of a change, not reconstruct
it from SSA temporaries, `Br N` depths and `proof` lines.

Non-goals: new semantics, a type system beyond what the verifier already checks, optimization.
Rux is `.rul` with structure and names. Every Rux construct lowers to a fixed `.rul` pattern.

## Pipeline

```
x.rux --rux--> x.rul --asm--> x.rl --vfy--> x.rl --x64--> ELF
```

- `rux` is a new selfhost tool, written in Rul (`rux/rux.rul`), built by `bootstrap.sh` as a
  fourth tool next to `asm`, `vfy`, `x64`. No Rust.
- `rux` reads stdin, writes `.rul` text on stdout, errors on stderr with `file:line:col`.
- The seed binaries are not touched. The first `rux` is built by the existing seed `asm`.
- Later `rux` is rewritten in Rux. Then a `rux` seed is checked in like `asm` and `x64`, and
  stage 2 == stage 3 is checked for it too.

## Why review gets easier

1. **Byte-identical gate.** For a ported file, `rux x.rux | asm` must give the same `.rl` bytes as
   the old hand-written `x.rul`. The reviewer reads the `.rux` diff only; the gate proves the
   lowering did not change behavior. Where a function cannot be byte-identical (evaluation order),
   the port is accepted only if the `check_*.sh` goldens stay unchanged, and the difference is
   listed in the PR.
2. **Mechanical lowering.** One table (below), no optimizer, no reordering. Output is
   deterministic and predictable.
3. **Readable output.** The emitted `.rul` carries `# x.rux:LINE` comments on each statement
   (comments do not change `.rl`), so a failing `vfy` error at node #n maps back to source.
4. **Escape hatch for incremental ports.** `asm { ... }` copies lines verbatim into the output.
   `vfy.rul` (9.8k lines) can move one function group per PR.

## Example: three real functions from `rux/vfy.rul`

Before (`vfy.rul:1492`):

```
Func vf::putc  # (1)
$n = RegionLoad i64x1 2 G_ERRL
$full = CmpLt 60000 $n
If $full
  Return 0
End
_ = RegionGrow 1 1
$b = Cast u8x1 %0
RegionStore u8x1 1 $n $b
$n1 = Add $n 1
RegionStore i64x1 2 G_ERRL $n1
End 0

Func vf::puts  # (2)
local %i = 2
%i = 0
Block
Loop
$done = CmpLt %i %1
$stop = MaskNot $done
BrIf $stop 1
$ix = Add %0 %i
$c = ConstDataLoad u8x1 0 $ix
$ci = Cast $c
_ = Call vf::putc($ci)
%i = Add %i 1
Br 0
End
End
End 0
```

Plus `export func vf::putc 0`, `proof auto rule=func_sig ...` and `func_region_effect ...` lines
elsewhere in the file (`vfy.rul:654`).

After:

```
module vf

region msg:     u8  slot 1 max 65536
region globals: i64 slot 2 len 256
data   strings: u8  seg 0

export fn putc(c: i64) -> i64 {
  let n = globals[G_ERRL]
  if 60000 < n { return 0 }
  grow msg 1
  msg[n] = u8(c)
  globals[G_ERRL] = n + 1
  return 0
}

export fn puts(off: i64, len: i64) -> i64 {
  var i = 0
  while i < len {
    putc(i64(strings[off + i]))
    i += 1
  }
  return 0
}
```

The `proof` and `func_region_effect` lines disappear: the compiler derives them (see "Proofs").

## Language

### Lexical
- Line comments `# ...`. Newlines end statements; `;` is optional. Blocks use `{ }`.
- Integer literals: decimal, `0x`, `-`. Float literals as in `asm` (correctly rounded decimal).
- String literals with the escapes `asm` already accepts (`\x00`), usable only in `data`.

### Types
`i64`, `u8`, `f64`, `bool` (mask), plus region/data element types. `i8 i16 i32 u16 u32 u64 usize isize`
are 64-bit values whose range is a proof obligation (`usize` is `u64`, `isize` is `i64`). `f32` is an `f64` rounded
to single precision after every operation (x86_64 only); it converts only from and to `f64`.
`fn f() -> noreturn` never returns: its body ends in `sys_exit` or a `noreturn` call (or an `if`/`else` of them),
it has no value, and a branch that ends in such a call ends the path. The only loop that counts is an empty one:
`loop @bound(1) { }` has no way out, its bound stops the program (trap 70). Narrowing and widening are
explicit calls: `u8(x)`, `i64(x)`, `f64(x)`. `bool` and `i64` never convert implicitly; the
compiler inserts the `Cast` that `.rul` needs only when the source writes `i64(b)`.
`T(x)` into a narrower type, `u8` included, is refused unless the value is proved to fit; `rulc` checks it, the plain
`rux | asm | vfy` pipeline does not. The same rule holds where an `i64` flows into a `u8` without a call: a `let` or
`var` declared `u8`, and a `u8` field of a struct (assignment, literal and compound assignment). An in-range literal or
constant, `x & m` with `m` in 0..255, `a \| b` of two such values and `i64(b)` of a `u8` need no proof, and neither does
a `+` of such values and of `i64(c)` of a `bool` whose largest possible sum is at most 255. `x += n` and `x -= n` on a
`u8` record field are accepted when a guard shows that the result stays in 0..255, for example
`if 0 <= r[i].a && r[i].a < 255 { r[i].a += 1 }`. A program outside the proof slice can use only the forms that need no
proof, or `truncate_u8`. In a generic `fn`, `T(x)` needs an argument that is statically a byte when the function is used
with `T = u8`; `truncate_t(x)` keeps the low bytes of the size of `T` on purpose (the whole value for `T = i64`).
`truncate_u8(x)`, `truncate_i8`, `truncate_i16`, `truncate_i32`, `truncate_i64`, `truncate_u16`, `truncate_u32`,
`truncate_u64`, `truncate_usize` and `truncate_isize` take one integer and keep its low bits on purpose, read as a
two's-complement value of the target type: `truncate_u8(70000)` is `112`, `truncate_i8(200)` is `-56`. One name per
type, like the conversions, so the target is written at the call and no generic syntax is needed. A contract may not
call them.

### Expressions (precedence high to low)
`f(x)` `a[i]` | unary `-` `!` | `* / %` | `+ -` | `<< >>` | `&` | `^` | `\|` | `< <= > >= == !=` | `&&` | `\|\|`

- Nested expressions lower to one SSA node per operator, evaluated left to right, depth first.
- `>>` is unsigned (`ShrU`); `>>>` would be signed if needed (open question 4).
- `&&` and `||` are non-short-circuit on `bool` (`MaskAnd`/`MaskOr`) because the existing code uses
  them that way. Short-circuit forms `and`/`or` can come later if a port needs them.
- `a > b` lowers to `CmpLt b a`; `a <= b` lowers to `MaskNot (CmpLt b a)`. Fixed, documented table.

### Statements

| Rux | Lowers to |
|---|---|
| `let x = e` | `$x = <e>` (name kept when it is a plain `let`; temporaries get `$t<N>`) |
| `var x = e` | `local %x = <slot>` once, then `%x = <e>` |
| `x = e`, `x += e` | `%x = <e>` / `%x = Add %x <e>` |
| `if c { A }` | `If $c` A `End` |
| `if c { A } else { B }` | `If $c` A `Else` B `End` |
| `while c { A }` | `Block` `Loop` `$c` `MaskNot` `BrIf $stop 1` A `Br 0` `End` `End` |
| `loop { A }` | `Block` `Loop` A `Br 0` `End` `End` |
| `break` / `continue` | `Br`/`BrIf` with the depth computed by the compiler |
| `return e` | `Return <e>` (at function end: `End <e>`) |
| `r[i] = e` | `RegionStore <ty> <slot> <i> <e>` |
| `r[i]` | `RegionLoad <ty> <slot> <i>` |
| `d[i]` (data) | `ConstDataLoad <ty> <seg> <i>` |
| `f(a, b)` | `Call f(a, b)`; unused result as `_ = Call ...` |
| `switch x { 1 => .. }` | `BrTable` with its `BrTableSpec` proof (P3) |

Parameters are `%0..`, `var`s get the next local indexes; the compiler assigns `local %x = N`.
`break`/`continue` depth is the number of enclosing `Block`/`Loop`/`If` frames; the programmer
never writes it.

### Declarations
- `const NAME = expr` (compile-time integer; same as `.rul`).
- `region name: ty slot N max M` / `len L` emits the `proof ... rule=region_decl`.
- `data name: ty seg N` for constant data segments.
- `struct Frame { kind, hdr, res }` makes `F_KIND = 0, F_HDR = 1, ...` and `F_SIZE = 3` from
  field order. This replaces the hand-numbered `F_*` / `FN_*` / `G_*` constant blocks.
- `export fn name(params) -> ty`: assigns the next export id in source order and emits `export func`.
- `module vf` prefixes names (`vf::putc`).

### Proofs
Derived, not written:
- `region_decl`: from `region` declarations.
- `func_sig`: from the signature.
- `func_region_effect`: default is today's behavior (all declared slots, `pre=owned post=owned`).
  Narrowing is an optional annotation `fn f() effects(msg, globals)`. Narrowing is a separate
  change after parity, because `vfy` results depend on it.
- `BrTableSpec`/`CallTable`: from `switch` (P3).
- Anything the compiler cannot derive stays available through `asm { proof ... }`.

## Phases (revised for a Rul-written compiler)

For full feature coverage (all 105 opcodes, all proof rules, FFI, tasks, columnar), P2 onward is
superseded by `highlevel-coverage.md` (phases C0 to C10).

- **P0** this document. Count which opcodes `rux/*.rul` really use, to fix the subset.
- **P1** `rux.rul`: lexer, parser, lowering for `let/var/if/while/loop/break/continue/return/fn/call`,
  scalar ops. Tests in `rux/tests/rux/`: one tiny `.rux` per feature with expected `.rul` and
  `.rl`, red before green. Gate `check_rux.sh`, same style as `check_asm.sh`.
- **P2** `region`, `data`, `const`, `struct`, `grow`, `asm { }`.
- **P3** derived proofs and `switch`.
- **P4** port `cli.rul` (smallest), then `asm.rul`, `vfy.rul`, `x64.rul`, in function-group PRs.
  Each PR: byte-identical `.rl`, or unchanged goldens with the list of differences.
- **P5** rewrite `rux.rul` in Rux; check in a seed; extend `bootstrap.sh` to stage 2 == stage 3
  for four tools.
- **P6** `rux fmt`, source-mapped diagnostics from `vfy`.

## Risks

- A parser in flat `.rul` is long. Mitigation: P1 supports only the ported subset, and the hand-written
  `rux.rul` is throwaway once P5 lands.
- Evaluation order may differ from hand-written code, so byte parity can fail on some functions.
  Mitigation: golden-based acceptance rule above.
- Bootstrap cycle: `rux` must build with seed `asm` only until P5.

## Open questions (check against `asm.rul` before P1)

1. Arguments of `RegionGrow 1 1` (slot, amount?) and its failure behavior.
2. `Cast $c` without a type, as in `vfy.rul:1517`: which source and destination types?
3. Whether `End 0` for a void-like function and `Return 0` are the same node pattern.
4. Resolved in `highlevel-coverage.md`: `>>` unsigned, `>>s` signed, `<u` unsigned compare.
5. Should `region` slot numbers stay explicit (`slot 2`), or be assigned by order like export ids?
   Explicit is safer for parity; order-assigned reads better.


---

# The implemented language (final state of the Rux work)

Everything above is the original design. This section is what `rux/rux.rux` implements. Decisions with their reasons are numbered 1-37 in `rux-open-questions.md`; the build and check procedure is in `rux-guide.md`; one row per opcode, directive and proof rule is in `rux-coverage.md`.

## Where the design changed

- The compiler is Rux itself (`rux/rux.rux`, seed `rux/seed-rux/rux`), not a Rul file; `bootstrap.sh` builds `rux` in three stages (stage 2 == stage 3).
- Sources of `cli`, `vfy`, `asm`, `x64`, `aarch64`, `tier0` and `tools/graph` are Rux (cut over with identical `.rl` bytes, decisions 37 and the Stage P table in `rux-progress.md`).
- `struct` is `record` (layout is the assembler's) and `enum` makes constants `Enum_member`; `>>` is `ShrU`, `>>s` is `ShrS`, `<u` is `CmpLtU`; `&&`/`||` do not short-circuit.
- Safety stays in `vfy`: `rux --check` only rejects what vfy would (0 false positives on the 631 vfy-accepted corpus programs).
- Floats: `f64` values and the builtins `sqrt floor ceil abs ln exp min max fma`; the x64 backend runs them only in columnar programs, so plain functions need `--target=any`.
- Comparisons with NaN: `x <= y` and `x >= y` give true when x or y is NaN, in a body and in a contract check. `<`, `>` and `==` give false, `!=` gives true. This differs from IEEE 754.

## Grammar (summary)

```
file     = item*
item     = module NAME | cap (NAME ("|" NAME)* | auto | NUM) | default attr* | const NAME = expr
         | struct NAME { f: ty, f: [ty; N], .. } | enum NAME { a, b(i64, ..), .. } | data NAME { K = "text" | hex "..", .. }
         | region NAME: ty slot N (len L | min A max B) [input|output] | export region .. | import region ..
         | region NAME: ENUM slot N len L          (a union region: N elements, see rux-types.md section 11)
         | region NAME: [ty; N] slot S              (a fixed array: no grow, free, move, drop, lease)
         | arena NAME: len N [mut] [align A] [ver V]
         | chan NAME: slot N cap C kind (i64 | region T max N)
         | extern "lib" fn NAME(ro|mut|i64, ..) -> ty [worker_safe]
         | fntable NAME = [f, g, ..]
         | [export|import] [worker|kernel|pipeline|entry] fn NAME(p: ty, ..) -> ty [effects(..)] attr* block
         | asm { raw .rul lines }
attr     = @depth(N) | @id(N) | @hdr | @label | @c_export("sym"[, "params"[, "ret"]]) | @fg(N) | @pol(p)
stmt     = let | var | assignment | if/else | while c @bound(N) | loop | for | switch | break/continue [if c]
         | return | lease NAME = r[a..b] { } | call-statement
expr     = precedence table above; calls f(x); r[i]; conversions i64() u8() f64(); call table[i](args)
raw      = op_Name(args) | un_Name(..) | st_Name(..) | nd_Name("lane", "k=v", ..) @fg(n) @pol(p) @tok(..) @proof(k)
```

## Lowering table (fixed, left to right, depth first, no optimizer)

| Rux | `.rul` |
|---|---|
| `let x = e` / `var x = e` / `x = e` | `$x = ..` / `local %x`, `%x = ..` |
| `a + b`, `-`, `*`, `/`, `%`, `&`, `\|`, `^`, `<<`, `>>`, `>>s` | `Add Sub Mul Div Rem BitAnd BitOr BitXor Shl ShrU ShrS` |
| `a < b`, `a > b`, `==`, `<u` | `CmpLt`, `CmpLt` swapped, `CmpEq`, `CmpLtU` |
| `<=`, `>=`, `!=`, `!` | `MaskNot` of the opposite, `MaskNot` |
| `&&`, `\|\|` | `MaskAnd`, `MaskOr` |
| `if` / `else` | `If` .. `Else` .. `End` |
| `while c @bound(N)` / `loop` | `Block Loop .. Br 0 End End` (+ `proof .. rule=loop_bound`) |
| `switch` | `Block`s around `BrTable` with `br_table` (dense cases, any order, gaps go to `else`) |
| `r[i]`, `r[i] = v`, `len`, `new`, `grow`, `free`, `move`, `drop`, `lease` | `RegionLoad/Store/Len/New/Grow/Free/Move/Drop`, `RegionLease`/`RegionEndLease` |
| `f(x)`, `call t[i](x)` | `Call` (+`CallArg`), `CallIndirect` with `call_table` |
| `fn f(..) @depth(N)` | `proof auto rule=depth_bound target=f lo=0 hi=N witness=0` |
| `extern` call with `ro/mut` | `FfiBuf`, `FfiCall` |
| `sys_*` | `SysArgc .. SysExit`, network syscalls (`cap NET`) |
| `send recv try_* recv_val close bind_eventfd`, `spawn join task_self cpu_count` | `Chan*`, `Task*`, `SysCpuCount` |

`task_self` and `cpu_count` are not supported on x86-64: the backend refuses a program that reaches one and names it.
| `col`, `store_col`, `sum`, `max_of`, `min_of`, `select`, `compact`, `slice`, `gather`, `assert_finite`, `ring_enqueue` | pipeline: `ArenaInput`, `ArenaMutate`, `Reduce*`, `SelectZero`, `FilterCompact`, `ArenaSlice`, `Gather`, `AssertContract`, `RingEnqueue`; kernel: `RegionColumn`, `RegionColumnStore` |
| `len(data)`, `data[i]` | `ConstDataLen`, `ConstDataLoad` |

## Loops, recursion and `DIVERGE`

A program without `cap DIVERGE` always ends. It has two ways to say where a repetition stops. `rulc` proves both (a number that it cannot show is a compile error), and both are also checked while the program runs, which matters for `--dev` and `--allow-unverified`:

- `while c @bound(N)`, `loop @bound(N)`: the loop goes back to its test at most N times; once more exits with code 70. The proof takes a measure from the test of the loop, from a `break if` or a leaving `if` at the top of the body, or from a variable that the body steps, and shows that it falls at each way back. So the limit of the loop needs a number: a `requires n <= N`, a guard before the loop, or a counter of the tries that the loop tests. For another measure write `iterations K <= E` with an invariant (`cost-clauses.md`).
- `fn f(..) @depth(N)`, N from 1 to 4096: from the entry of `f` at most N frames, `f` included, are on the call stack; one more exits with code 70. The proof needs a `requires` with both limits of an argument (or of the distance of two) that moves one way at each call round the circle. Every call cycle needs `@depth` on one of its functions. A chain of calls outside cycles that is already deeper than N is refused at compile time (only without `DIVERGE`). `@depth` does not cover recursion through a `fntable`, which needs `DIVERGE`.

With `cap DIVERGE` loops and recursion need no bound. The call stack still ends at 4096 frames or 1048576 frame units: exit code 78 and the line `stack limit exceeded (call depth over 4096 or frame budget over 1048576)` on stderr (a `--shared` library gives the code without the line). Both limits also hold without `DIVERGE`: `@depth(4096)` called from `main` is 4097 frames, and a smaller N with a large frame passes the units. Code 75 means a blocked program.

`mem N` in the program is its memory budget: `rux` adds the longest length of every region, in bytes, those of the modules and of the compiler included, and refuses the program when the sum is above `N`. What it does not count is listed in `crash-proof-plan.md`, P2.

`cap auto` adds `DIVERGE` for a loop without `@bound` and for a call cycle without `@depth`, including a cycle through a `fntable`.

`@depth` is checked by the x64 backend and by the interpreter `tier0`. The aarch64 and wasm backends do not count calls, so they refuse a program with `@depth` and name it.

The proof of memory safety covers `loop`, `switch`, `break` and `continue` (`rux-proof.md`, section 51). For a loop without `@bound` it says nothing about the end of the loop (cap `DIVERGE` tells so); the accesses of every iteration are still proved.

## Proof forms added in the last round

- `r[i] @bound(N)` and `group[i] @bound(N)`: `region_index_in_bounds` and `const_data_in_bounds` proofs on a load or store (vfy proves `i` is a constant or `x & MASK` below N).
- `if c @sig(i64) { a } else { b }`: a value `if` with a `block_sig` proof (`f64` too).
- `col`, `col4`, `col1` and `store_col` on a `bool` region in a `kernel fn`: mask columns (`maskx8`, `maskx4`, `maskx1`).
- `func_proof_base` has no form (the linker writes it); see the last table of `rux-coverage.md`.

## Diagnostics

All messages are listed in `rux-diagnostics.md`.
