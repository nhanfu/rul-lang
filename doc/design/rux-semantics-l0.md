# L0: formal semantics of the Rux proof subset and of Rul (design)

Status (2026-12-28): the Rux part is written in Lean: `tools/lean/RulSem.lean`, an interpreter for a subset (i64, regions of fixed
size, `if`, `while` with `@bound`, calls without recursion, `requires`, `ensures`). It matches the 83 cases of the corpus that
lie in the subset (`memsafe-complete.md` section 7, E2). A semantics of Rul is not written. Parent plan: `memsafe-complete.md` (target (b): a compiler-level theorem
in Lean; Lean checks the semantics and the rules, it is not a trusted kernel for Rux, D-P25).

The rules below are read from `doc/rul_spec_v1.md`, `rux/x64.rux` and `rux/rux.rux` at the run-28 state.
Where a rule comes from the backend and not from the spec, it says so. A point marked OPEN is not yet checked against
the code; no Lean definition may be written for it before it is.

## 1. What the semantics is for

1. L1: every obligation rule of the kernel is sound with respect to the Rux semantics.
2. L3: the x64 code performs the same region accesses as the source semantics.

So the observable of a run is not only the result. It is the **trace**: the list of region accesses
`(read|write, region, index, length at the access)`, the output bytes, and the end (`exit n` or `trap code`).
Memory safety is the statement: every access in the trace has `0 <= index < length`.

## 2. Values and state (shared by Rux and Rul)

| Thing | Model |
|---|---|
| i64 | `BitVec 64`; `+ - *` wrap (spec, opcodes 0x10..0x12) |
| u8 | `BitVec 8`; Rux has no u8 arithmetic (only i64 and f64); conversion `u8(x)` keeps the low 8 bits (OPEN: check the Cast code) |
| bool | `Bool` (`BoolMask` scalar in Rul) |
| f64 | IEEE-754 binary64. In L0 an opaque type with the operations; no L1 rule speaks of it |
| region | `{ decl : (elem, min, max, role), data : Array elem, len = data.size }` |
| locals | finite map, at most 64 in scope |
| call depth, stack units | counters; past the limit the run traps 75 |

Region invariant that L1 uses (D-P63): `len <= max`; `len >= min` unless a `move` or a channel receive set it.
Initial state: `len = min`; the input region starts empty and is filled from stdin before the entry (`vfy` demands
`min = 0` for it). This invariant is a lemma to prove about the semantics, not an axiom.

## 3. Traps (ISA exit codes, `rul_spec_v1.md`)

70 loop bound or assert; 71 region, slice, constant data or FFI buffer out of bounds; 72 integer division or
remainder by zero, or `MIN / -1`; 73 bad float to int; 74 region allocation or growth; 75 call depth or stack;
76 indirect call index. A failed Rux contract exits 63 (D-M16 amended; OPEN: confirm the current lowering).
A trap ends the run. A trap is a defined outcome, not an error of the semantics.

## 4. Rux subset (abstract syntax)

```
item    ::= const | region | fn | spec fn | lemma | entry fn
fn      ::= fn name(params <= 4) -> type  requires* ensures*  block
stmt    ::= let x = e | var x = e | x op= e | R[e] op= e | if e block else block
          | while e @bound(n)? invariant? block | return e | e
e       ::= literal | x | const | e binop e | unop e | R[e] | f(e*) | builtin(e*)
binop   ::= + - * / % & | ^ << >> >>s == != < <= > >= <u && ||
builtin ::= len new grow free drop u8 i64 ...
```

Outside the subset of L0: `loop`, `switch`, `continue`, leases, moves, channels, tasks, coroutines, syscalls, FFI.
For L1 they are one rule: an unknown call may write any region and, if it resizes, set any length in `0..max`.
The generator's forgetting of cells and lengths must be shown to agree with that rule.

## 5. Rux small-step rules (points that are not obvious)

Configuration: `(code, locals, regions, stack, trace)`. A step is deterministic for the subset.

- Operands are evaluated left to right. `&&` and `||` do **not** short circuit: both operands run (D-P64 was a
  soundness hole from assuming otherwise in the generator).
- `R[e]`: evaluate `e` to `i`; if `i` as unsigned is `>= len(R)`, trap 71 (backend: unsigned compare), else append the
  access to the trace.
- `R[e] op= v`: the index first, then the value; the bounds check is at the access. A call inside `v` may change
  `len(R)` before the check.
- `x << k`, `x >> k`, `x >>s k`: the count is taken `& 63` (`& 7` for u8). `>>` is logical, `>>s` arithmetic.
- `/` and `%` truncate toward zero; the remainder has the sign of the dividend; traps as in section 3.
- `while c @bound(n)`: past `n` back edges, trap 70. Without `@bound` the capability `DIVERGE` is needed and a run
  may not end; L1 is a partial-correctness statement.
- `new(R, n)`: trap 74 unless `min <= n <= max`; the contents become `n` zeros. `grow(R, k)`: trap 74 if `k < 0` or
  `len + k > max`; returns the new length. `free(R)`, `drop(R)`: length 0 (only `min = 0`).
- Contracts are run-time checks **and** they execute: an index in a `requires`, `ensures` or `invariant` is a real
  access (see section 8, H1, closed by D-P65).

## 6. Rul semantics

Rul is the SSA node text of `rul_spec_v1.md` (105 opcodes, frozen). L0 covers the opcodes that the lowering of the
subset emits: constants and locals (0x05..0x07), scalar arithmetic, compares and bit operations (0x10..0x2F,
0x38, 0x39), `AssertContract`, control (0x50..0x5A), regions (0x60..0x65, plus 0x68 and 0x69 for the frame rule).

- A function is a list of nodes with structured blocks; a node's value is in an environment `node -> value`;
  `Br n` leaves `n` blocks (a loop label restarts it).
- `proof_idx -> RegionIndexInBounds` removes the run-time check only in the backend. In L0 the check is always
  there; the statement "the check never fires" is what L3 must prove for every removed check.
- The exact set of emitted opcodes is to be taken from the lowering (`rux::lower_*`), not from this list (OPEN).

The relation between Rux and Rul is `lower`. L3 states it as: for every program of the subset, the trace of
`lower(P)` under the Rul semantics equals the trace of `P` under the Rux semantics.

## 7. Lean layout (not created)

```
lean-proof/RulSem/Value.lean    i64, u8, region, trace, trap
lean-proof/RulSem/Rux.lean      syntax, step, Safe (every access of every run is in bounds)
lean-proof/RulSem/Rul.lean      nodes, step
lean-proof/RulSem/Cert.lean     the .oblig language and the checking function of each rule
lean-proof/RulSem/Sound.lean    one theorem per rule, R13 first
lean-proof/RulSem/Run.lean      an executable interpreter for the gate
```

Toolchain: the existing `lean-proof` project (`leanprover/lean4:v4.37.0`, Mathlib).

Gate of L0: the interpreter runs the part of the 1069-case corpus that lies in the subset and matches the existing
outputs and exit codes. A mismatch is a defect of the semantics (or a real backend bug to report), never a reason to
change a golden. The number of corpus cases in the subset is to be measured first; it is not known now.

## 8. What L1 has to discharge, beyond the rules

The kernel checks arithmetic. The hypotheses `ssa`, `cell` and the `mono`/`store` lines come from the generator and are
trusted. A compiler-level theorem needs each of them as a lemma about the semantics:

| Fact written by the generator | Lemma needed |
|---|---|
| SSA equalities (D-M5) | a variable has the value of its last definition; havoc after branches and loops |
| arithmetic as integers (D-M6, D-M14) | within the checked bounds, i64 wrap-around does not happen |
| division (D-P15), mask and shifts (D-P61) | the definitions of `idiv`, `and`, `shl`, `shr`, `sar` |
| cells, stores, frames (D-M12, D-P46, D-P47) | read after write, and reads across stores |
| region lengths (D-P63) | the region invariant of section 2, and which statements can change a length |
| counter invariant (D-P62) | nothing: it is an obligation the kernel checks |

The obligation list itself must be complete: **every access of the program has its two obligations.** This is not
a kernel property. L1 needs either a proof about the generator's traversal, or an independent Lean function that
lists the accesses of the source and compares them with the certificate. The second is smaller and is recommended.

Holes found so far (the open ones make the claim of section 1 false today):

- H1. CLOSED (D-P65, `rux-proof.md` section 37). An index inside a contract had no bounds obligation:
  `requires a[i] == a[i]` with `i = 100` was accepted and trapped 71. Every index of a contract now has its obligations.
- H2. CLOSED (D-P75, commit 31347f5). vfy accepted a constant index past the region size (V-1 of the plan); it now refuses
  it with `RegionIndexOutOfBounds`.
- H3. CLOSED for the obligations (D-P66 and D-P68, `rux-proof.md` sections 38 and 40). Ranges of syscalls and FFI
  buffers and the columns of a `kernel fn` (`col(R, n)`, `store_col`) have obligations. Limit: a `requires` in a columnar
  `kernel fn` does not build (vfy refuses the branch), so a column length taken from a parameter cannot be proved.

## 9. Decisions for the lead

1. H3: ranges are inside the claim (D-P66, D-P68). Open: how a `kernel fn` states a fact about its length parameter
   (`rux-proof.md` section 40).
2. Completeness of the obligation list: the independent Lean lister (recommended) or a proof about `rux.rux`.
3. Contracts (H1): decided, obligations (D-P65).
