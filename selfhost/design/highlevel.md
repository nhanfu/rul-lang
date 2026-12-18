# Rux: a readable source language that compiles to `.rul`

Status: design draft (P0). Nothing is implemented. "Rux" and `.rux` are working names.

## Goal

Make selfhost code easy to review. A reviewer should read the intent of a change, not reconstruct
it from SSA temporaries, `Br N` depths and `proof` lines.

Non-goals: new semantics, a type system beyond what the verifier already checks, optimization.
Rux is `.rul` with structure and names. Every Rux construct lowers to a fixed `.rul` pattern.

## Pipeline

```
x.rux --rux--> x.rul --asm--> x.rl --vfy--> x.rl --x64--> ELF
```

- `rux` is a new selfhost tool, written in Rul (`selfhost/rux.rul`), built by `bootstrap.sh` as a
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

## Example: three real functions from `selfhost/vfy.rul`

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
`i64`, `u8`, `f64`, `bool` (mask), plus region/data element types. Narrowing and widening are
explicit calls: `u8(x)`, `i64(x)`, `f64(x)`. `bool` and `i64` never convert implicitly; the
compiler inserts the `Cast` that `.rul` needs only when the source writes `i64(b)`.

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

- **P0** this document. Count which opcodes `selfhost/*.rul` really use, to fix the subset.
- **P1** `rux.rul`: lexer, parser, lowering for `let/var/if/while/loop/break/continue/return/fn/call`,
  scalar ops. Tests in `selfhost/tests/rux/`: one tiny `.rux` per feature with expected `.rul` and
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
