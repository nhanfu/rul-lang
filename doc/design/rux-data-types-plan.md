# Rux data types: plan (status: approved by the user; phases 2 and 3 done)

Status: approved by the user on the recommendations in section 10 (phase 1 as in `rux-types.md`, phase 2 next). Earlier text: This plan extends `rux-types.md`, which covers tagged unions, fixed arrays and records. It adds what
Rust and Rattle offer that Rux lacks, and fixes the order, the decisions and the gates. Nothing here changes code.
Each step is gated like the I/O work: red tests first, then the change, then the gates in section 8.

## 1. Goal

Programs can model real data (records, variants with data, optional values, results, generic containers) and the
proof kernel still accepts only what is memory safe. Every new type lowers to regions, so the existing bounds, typestate
and region size checks keep applying. A new type adds no new trusted rule unless a decision in section 4 says so.

## 2. Current state (verified in the tree, commit 0b4c3be)

- Scalars: `i64`, `u8`, `f64`, `bool`. Region element types: the scalars above.
- Fixed arrays `[ty; N]` exist as region declarations. `N` must be an integer literal: `const N = 8` is refused
  ("an array length ... is an integer literal").
- `record NAME { ... }` gives field offsets. Element access `hdrs[i].field` (read and write) and nested records work
  (commit 3c59014). A record is not a value: no `let r: NAME`, no passing or returning a record.
- `enum NAME { a, b }` gives integer constants. Members carry no data.
- Contracts cannot call `len` (refused: "a contract or a pure fn may call only a pure fn"). Loop invariants have the same
  restriction. A length has to be copied to a `let` first.
- No references as values, no generics, no traits, no closures, no recursive types, no strings beyond bytes.
- Region lifetimes: `new`, `grow`, `free` (only when `min 0`), `drop`, `move`, `lease`. There is no operation that
  shrinks a region's length. Removing an element means shifting and keeping a count (verified: `shift_dyn.rux`).
- The proof kernel does not derive an upper bound for a product of two variables, except a square or a product fixed by
  an equality (`rux-proof.md`, section 49, "Open"). This matters for generics, see D-D15.

## 3. What Rust and Rattle do, and what Rux takes

| Feature | Rust | Rattle | Rux plan |
|---|---|---|---|
| Structs as values | yes, owned, copied if `Copy` | yes, linear unless `Drop` | move-only values in phase 2 (D-D4) |
| Enums with data, `match` | yes, must be exhaustive | yes, a linear arm must take its fields | phase 1, exhaustive `switch` (D-D5) |
| Fixed arrays `[T; N]` | yes | yes | phase 1, as `rux-types.md` T3 |
| `Option`, `Result` | library enums, `?` sugar | library enums | library over enums, `?` deferred (D-D8) |
| Generics | monomorphised (one copy per type) | compiled once | phase 3, compiled once, with a type descriptor (D-D11) |
| Traits (bounds on `T`) | yes | yes, with contracts that each impl proves | phase 3, with bounds and impl checks (D-D12) |
| References `&`, `&mut` | yes, checked by borrow checker | yes, `&` and `&mut`, checked and proved | no references as values (D-D3) |
| Heap, `Box`, `Vec` | yes | `Vec` is a library type with contracts | no heap objects; pools of indices and growable regions |
| Recursive types | through `Box` | yes | not in v1; trees are pools (D-D2) |
| Drop and destructors | yes | yes, a linear type has no implicit drop | `drop` is an explicit region operation, no user destructor |
| Proof of memory safety | borrow checker, unsafe is trusted | proofs per function, unsafe is proved | kernel and vfy on regions, no unsafe in Rux |

Rattle's useful lessons for Rux: a linear value must be consumed exactly once, and an arm that does not consume its
fields is an error (Rux's typestate already does this for regions); a generic function is compiled once; a trait's
operations come with contracts that every impl must meet.

## 4. Decisions

Each decision is recommended. Decisions D-D9, D-D11 and D-D12 are the user's own choices (approved). The others are
the plan's recommendations, and each consequence example shows what goes wrong with the other choice.

- D-D1. Scope order: enums with data and fixed arrays first (phase 1, `rux-types.md` T2 and T3), records as values
  second (phase 2), generics and traits third (phase 3), then the library types (phase 4), which use them. Reason: the
  proof kernel needs a tagged formula tree first. Other choice: records first. Consequence: a record value needs a copy
  or move rule before any proof uses it, so the kernel work would wait longer.

- D-D2. No recursive types. A tree is a pool of nodes in one region, and children are indices. Reason: Rux has no
  pointers, and a recursive type needs a heap or boxes. Other choice: `Box`-like recursive enums. Consequence: a node
  would own its children by a pointer, and a freed parent leaves the children dangling. The pool form makes a stale
  index a bounds error (trap 71), not a dangling read.

- D-D3. No references as values in v1. A function returns or stores data by value or by index. Reason: a reference into
  a growable region becomes invalid when `grow` moves the region. Other choice: references with a borrow check.
  Consequence example: `let r = &v[2]; grow(v, 8); return r` reads the old buffer; the design refuses the program at
  the `let`, so the bug never reaches the kernel. Revisit only with a lifetime rule in the proof.

- D-D4. Records are move-only in v1. There is no implicit copy. Reason: a record with a region field copied by value
  would have two owners of one region. Other choice: `Copy` for records with scalar fields only. Consequence example:
  `let a = rec; let b = rec;` with a region field would give two owners and a double `free`. Scalar-only `Copy` can be
  added later as a separate decision, with a test for each field kind.

- D-D5. `match` (or `switch` on the tag) must cover every variant, or have a `_` arm. A missing variant is a compile
  error. Reason: Rust does the same, and a silently ignored variant is a wrong answer, not a memory error. Other choice:
  a missing arm falls through to a trap. Consequence example: a new variant `Tail` added to `Prop` is ignored by a
  tree walker that does not list it; the walker returns 0 for every `Tail` node, and no check reports it.

- D-D6. Reading a payload is allowed only inside the arm for that variant. Reason: the payload area is shared, so
  reading another variant's payload reads an old value. Other choice: any read, returning whatever is stored.
  Consequence example: `Atom(a, b, c)` stores three values; reading the first field of `Not(x)` in the `Atom` arm
  reads `a`, silently. The design refuses the read at compile time.

- D-D7. Fixed array sizes are integer literals, as today. Reason: the kernel and the type checker need the size as a
  number, and contracts cannot call `len` (checked). Other choice: a `const` size. Consequence: today a `const` size
  is refused with "an array length ... is an integer literal"; changing this later needs the constant folding step
  first, and it is not in this plan.

- D-D8. `Option` and `Result` are library enums in `packages/`, not keywords. The `?` operator is deferred. Reason: it
  needs early return from a nested expression, which the lowering does not have. Other choice: built-in keywords.
  Consequence: the library form costs one `match` per use, which is verbose but has no new rule to prove.

- D-D9 (user decision: generics are in scope). Generics are added in phase 3, for type parameters over scalars,
  records and enums. Reason: the library types in phase 4 (`Option<T>`, `Result<T, E>`, typed vectors and maps) need
  them. Other choice: three copies of each library type. Consequence: three copies of `Option` for `i64`, `u8` and a
  record would triple the code to maintain and to prove.

- D-D11 (user decision: compile once, with type information passed as a value). A generic function or type is compiled
  once per declaration. Each call passes a type descriptor: a value that gives the type's size in bytes, its alignment,
  its kind (scalar, record, enum), and for a record its field offsets, and for an enum its variant count and payload size.
  Reason: one copy of the code, and a type's layout is read from its descriptor at run time, as in Rattle. Other choice:
  one copy per type, as in Rust. Consequence example: `get<T>(v, i)` reads at `i * size`, where `size` comes from the
  descriptor. A descriptor with `size = 8` passed for `u8` would read 8 bytes per element and return a wrong value,
  without an error, unless the descriptor is checked (see D-D14).

- D-D12 (user decision: traits are allowed). A trait is a set of named operations, with contracts that each impl must
  prove. A generic may use an operation on `T` only if `T` has a bound that names it, as in `fn max<T: Ord>(a: T, b: T)`.
  Reason: without a bound the body cannot assume the operation exists, and with a bound the kernel can check the call
  against the contract. Other choice: no traits. Consequence example: `fn max<T>(a: T, b: T) -> T { if a < b { b } else { a } }`
  is refused at the definition, because `<` is not in a bound on `T`. Without this rule the error would show only for the
  types the body happens to be used at.

- D-D13 (recommended, not decided by the user). No limit on the number of instances. Reason: with one copy of the code,
  an instance costs a descriptor (data), not a copy of code or a proof. Other choice: a limit of 16 instances, which is
  the plan's earlier proposal. It is now not needed, and the user's direction removes its reason.

- D-D14 (recommended, needs the user's approval). The type descriptor is an input from the generator, and the generator's
  facts are not checked by the kernel (D-M17). So a wrong descriptor is a trusted-base fault: the proof passes and the
  program reads the wrong bytes. Recommendation: the descriptor is computed by the compiler from the declaration only, the
  kernel receives the descriptor's size as a fact tied to the declaration, and each descriptor field gets a vfy mutant.
  Other choice: trust the generator. Consequence: a bad `size` for `u8` is invisible to the kernel and to the tests that
  only run valid programs.

- D-D15 (recommended, a known gap). Generic indexing reads at `i * size`, a product of a variable and a value that is
  only known at run time. The kernel does not derive an upper bound for such a product (see section 2). Recommendation:
  phase 3 starts with the kernel gap study (step P3-W0), and no generic indexing is enabled until its red test passes.
  Other choice: prove each generic access by hand. Consequence: without the gap closed, every generic vector access is
  refused by the kernel, which blocks the library types in phase 4.

- D-D10. Each new construct gets its facts from the generator, and each fact is listed in `rux-proof.md`. For a tag
  test, the arm gets the fact `tag == k`. For a payload read, the fact is the arm's variant. Reason: without the fact
  the kernel refuses correct code; with a wrong fact it accepts wrong code. Other choice: no facts, so every arm must
  be proved by hand. Consequence: `match` on a 10-variant enum becomes 10 proofs without the fact.

## 5. Phases and gates

Each step: red tests first, then the change, then the gates in section 8. A step that breaks an existing test stops
and the cause is written here before the next step.

- P1 (enums with data, fixed arrays). Follows the plan in `rux-types.md` section 7 (steps W1 to W6). Red tests from
  section 8 of that file. No new step is added here.

- P2 (records as values, D-D4).
  - P2-W1: red tests `rec_value_rw` (a field written through a value and read back), `rec_move` (a moved record is
    not readable: compile error), `err_rec_use_after_move` (refused).
  - P2-W2: a record value is a region slot. `let`, passing and returning move it. Gate: the three tests above.
  - P2-W3: field access on a value lowers to the same offset as `hdrs[i].field`. Gate: `rec_field_rw` (from 3c59014)
    still passes, and a value access and an element access give the same result.

- P3 (generics and traits, D-D9, D-D11, D-D12, D-D14, D-D15).
  - P3-W0: kernel gap study for a product `i * size` with `size` a run-time value. Red test `gen_index_product`
    (an access `v[i * size]` with `i < n` and `n * size <= len`). Gate: the test is proved, or the gap is written here
    with the rule that would close it, and P3-W3 waits for it.
  - P3-W1: red tests `gen_fn_i64_u8` (one generic function at `i64` and `u8`, exit code), `gen_bad_op` (`<` on an
    unbounded type parameter is refused at the definition), `gen_trait_ok` (a bounded `max<T: Ord>` at `i64`, exit
    code), `gen_trait_missing_impl` (a call at a type without the impl is refused), `gen_desc_mutant` (a descriptor with
    a wrong size is refused by the kernel, D-D14).
  - P3-W2: the descriptor. The compiler emits one per instantiation from the declaration. Gate: `gen_desc_mutant`
    refused; each descriptor field has a vfy mutant that is refused.
  - P3-W3: compile once. A call passes the descriptor. Gate: `gen_fn_i64_u8` passes with the same code for both types;
    P3-W0 is closed.
  - P3-W4: traits. Declaration with operations and contracts, bounds, impl check. Gate: `gen_trait_ok` passes,
    `gen_bad_op` and `gen_trait_missing_impl` refused with their `.err` text.
  - P3-W5: generic declarations `struct Pool<T>`. Red test `gen_pool_two_types` (exit code for `i64` and `u8`).

- P4 (library types, uses P3).
  - P4-W1: `Option<T>` and `Result<T, E>` in `packages/`. Red tests: `opt_some_none` (exit code), `res_err_path`
    (exit code).
  - P4-W2: a `match` over `Result` that misses `Err` is refused (D-D5).
  - P4-W3: a bounded `max` and a hash map over a bounded key (D-D12). Red tests `map_key_bound` (exit code) and
    `map_key_missing` (refused).

### Implementation notes (P2)

- V1. Forms. `let r: NAME = <value>` or `let r = <value>`, where the value is a literal `NAME { f: e, .. }` (every field
  once, a nested record as a nested literal), the name of a record value, or a call that returns a record. `return` takes
  the same three forms. An argument is the name of a record value. `r.f` and `r.f.g` are read and written. `var` and
  the assignment of a whole record are refused.
- V2. Storage. Each record `let`, record parameter and record result is a region that the compiler declares (`min 0`, `max`
  the stride of the record), on a slot that no program region uses. A program has at most 64 regions and record values.
  The offset of `r.f` comes from the same function as the offset of `hdrs[i].f` (`rec_path_at`).
- V3. Move. A move is `RegionDrop` of the target and `RegionMove`, which exchanges two buffers and copies no cell. The
  source is given a new zeroed buffer content (`RegionNew`) before the next call, branch, loop or return, because the
  verifier takes the same region states at each join. No new node kind; vfy and x64 are not changed.
- V4. Two checks of a moved record. The compiler refuses the read or the write after the move, over branches and `switch`
  arms, and refuses a move inside a loop of a record declared outside it. vfy refuses the access as `UseOfMovedRegion`
  until the source gets its new content (`err_rec_use_after_move.nocheck`). After that point only the compiler's check holds:
  the access would read zeros, which is memory safe and wrong.
- V5. No recursion. A function with a record value has one region per name, so a second activation would overwrite the first.
  A function that can reach itself through calls, a function table or a function name is refused.
- V6. Refused places: a worker, coroutine, kernel, pure or spec function, a function with an `effects` clause, and a record
  parameter or result on an exported, imported or table function. An ordinary function with record values may be called
  from a worker: each thread has its own regions.
- V7. Proof generator. No fact is added: a field of a record value is an opaque value in the obligations. So
  `if r.i < n { v[r.i] = 0 }` is refused by the kernel; `let i = r.i` first makes it provable. A `requires` on a field of a record
  parameter is checked at run time under `--no-kernel`, and the kernel refuses each call because it cannot show it.
- V8. Mutants (`golden/vfy/mutants/rux/`): `rec_ok` (accept), `rec_moved_read`, `rec_moved_write` and `rec_field_offset`
  (rejected). `rec_field_offset` reads past the record. An offset of another field inside the same record is accepted
  by vfy, which does not know the fields; the run tests cover that case (`rec_value_elem`).
- V9. The test named `rec_field_rw` in P2-W3 does not exist: commit 3c59014 added `rec_rw`, `rec_nested`, `rec_oob` and
  `rec_unknown_field`. The gate uses these four.

## 6. Red tests (phases 2 to 4)

| Name | Kind | Expected |
|---|---|---|
| `rec_value_rw` | run | a record value is written, read back, exit code matches |
| `rec_move` | run | a record moved to a second `let` is readable there |
| `err_rec_use_after_move` | compile error | reading the first `let` after the move is refused |
| `enum_missing_arm` | compile error | a `match` without `Tail` and without `_` is refused |
| `enum_wrong_payload` | compile error | a payload read in the wrong arm is refused (D-D6) |
| `gen_index_product` | proof | `v[i * size]` with `i < n` and `n * size <= len` is proved (D-D15) |
| `gen_fn_i64_u8` | run | one generic function, one copy of code, right results at `i64` and `u8` |
| `gen_bad_op` | compile error | `<` on an unbounded type parameter is refused at the definition |
| `gen_trait_ok` | run | `max<T: Ord>` at `i64` gives the larger value |
| `gen_trait_missing_impl` | compile error | a call at a type with no `Ord` impl is refused |
| `gen_desc_mutant` | compile error | a descriptor with a wrong size is refused (D-D14) |
| `gen_pool_two_types` | run | a generic `Pool<T>` used at two types, exit code matches |
| `opt_some_none` | run | `Option<i64>` built and matched in both arms |
| `res_err_path` | run | `Result<i64, i64>` error path returns the error code |
| `map_key_bound` | run | a map with a key type that has the bound, exit code matches |
| `map_key_missing` | compile error | a map with a key type without the bound is refused |

## 7. Memory safety

- Every value lives in a region or is a scalar. A new construct cannot create a pointer.
- Each misuse is a compile error, a vfy rejection, or a bounds trap (71). Each gets a negative test.
- New vfy mutants: a tag out of range, a payload read in the wrong arm, a moved record read, a wrong descriptor field.
- Existing mutants do not change. A change to an existing mutant needs a reason written here.

## 8. Gates

Same set as for the memory-safety work: `bootstrap.sh` (stage 2 equals stage 3), `tests/attack/run.sh`,
`tests/attack_div/run.sh` (only `refuse_ffitrust_01_memsetlen` may fail), `check_proof.sh` (fail 0), `check_vfy`,
`check_x64`, `check_cli`, `check_m7`, `check_rux` (the known failure `verr_kernel_mask1` is reported separately), and
the shared tests. A new gate is added only when a step needs one, and it is written in this section.

## 9. What is not verified

- Layout on aarch64, macOS and Windows. Only x86_64 Linux is gated.
- Performance of `match` on large enums, and of descriptor lookup at run time. No measurement exists.
- The `?` operator is not designed here (D-D8).
- Whether the proof kernel's facts for tags (D-D10) and for descriptors (D-D14) are complete. Each fact needs a kernel
  test before it is used.
- User-visible reflection (for example `Hdr.COUNT` or field names as data) is not in this plan. The descriptor is internal
  to generics. Reflection for programs is a separate decision, deferred by the user.

## 10. Questions for the user (answered: all recommendations approved; D-D13 limit dropped; reflection scope as stated in section 9)

1. Phase 2 (records as values): approve before P2-W1 starts?
2. `Option` and `Result` in the library (D-D8): approve the library form?
3. D-D14: should the kernel check the descriptor's size as a fact (a new kernel rule, with a Lean argument), or should
   the descriptor stay in the trusted base, with mutants only?
4. D-D13: confirm that the limit of 16 instances is dropped.
5. Reflection: confirm that only the internal descriptor is in scope now, and user-visible reflection stays deferred.

## 11. Decisions made during phase 3

- D-D16 (P3-W0). The gap of D-D15 is closed by a kernel rule, R16: rule R1 with one more atom, the product of two hyps of the
  obligation. `rule R16 I J C1 .. CK` names the hyps I and J, the kernel expands their product over the declared monomials, and the last
  number is the coefficient of the product. For `v[i * size]` with `i < n`, `1 <= size`, `n * size <= len`, the product
  (n - 1 - i) * (size - 1) >= 0 and the hyps give len - 1 - i * size >= 0.
  Reason: no rule had the product of two different values (R13 is a square, R10 needs an equality).
  Other choice: a fact of the generator (tag `ssa`), as for division (D-P78), with no kernel change. Consequence example: a generator that
  writes the fact `(n - i) * size >= size` for `i <= n` proves `v[n * size]`, one element past the end, and the kernel does not see it. With R16 the
  same obligation has no certificate (`bad_gen_index_product`, mutant `r16_off_by_one`).
  Soundness: `r16_sound` in `lean-proof/RulSem/Kernel/R16.lean`; the only condition is the meaning of the `mono` lines, as for R12 and R13.
- D-D17 (P3-W0). The kernel keeps its cap of 4000 lines: R13 now calls the product function of R10 (`ob::xprod`) and R1 ends with
  `ob::xzero`, which it repeated. The file has 4000 lines. Reason: the cap bounds the trusted base (D-P50). Other choice: raise the cap.
  Consequence example: every later rule could ask for the same, and the kernel stops being a file that one person can read.
- D-D18 (P3-W0). The producer of R16 (`ob_pr_try`) handles a product of two different values in the goal, and leaves a square to D-P76.
  Reason: with squares, `ok_pin_big` gets a second proof and the check `op-r12gen` of `check_proof.sh`, which shows that this program needs
  R12, stops working. Other choice: change that check. Consequence example: a fault in the producer of R12 would no longer fail a test.

- D-D19 (P3-W3). A generic function is one ordinary function with one hidden last parameter: the byte offset of the descriptor of T in a
  constant data segment. A value of T is carried as an i64; a `u8` argument is widened at the call and the result is cast back.
  Reason: one copy of code, no new opcode (D-T4), and the arguments keep their positions. Other choice: the descriptor first. Consequence
  example: every contract, message and register of the explicit parameters would move by one. Limits: at most 3 explicit parameters.
- D-D20 (P3-W3). One type parameter for each declaration, taken from the types of the arguments. Reason: each one costs a register parameter
  of the four. Other choice: two. Consequence example: `Result<T, E>` of P4-W1 cannot be written as a generic struct with both; P4 must
  lift this first. A `T` that is in no parameter type is refused at the definition (`fn zero<T>(n: i64)`).
- D-D21 (P3-W2). The descriptor table holds, for `i64`, `u8`, each record and each enum, the declaration (kind, count, field types or
  payload counts) and then the descriptor (size, alignment, kind, count, payload size, number, field offsets), in natural byte layout.
  It is written when the program has a generic declaration. The verifier recomputes each descriptor from the declaration part. The segment
  is marked by the witness of its `ConstDataSeg` proof (0: plain data, as before; 1: descriptors), written `data seg N types hex "..."`.
  Reason: no new opcode and no new proof rule. Other choice: a new rule. Consequence example: every tool that reads an image would need it.
  The table has one descriptor for each type that can be an argument, not only for those used: D-D11 asked for one per instantiation. The header
  is written before the bodies are lowered, so the set in use is not known yet; an unused one costs 48 bytes or more of data and no code.
- D-D22 (P3-W2, D-D14). The kernel gets, for each descriptor field, the goals `written - declared >= 0` and `declared - written >= 0`. The declared
  value comes from a second computation over the declaration (`gn_want_*`), which shares no code with the one that writes the bytes. No kernel rule
  is added. Other choice: a rule that reads the declaration. Consequence example: `size = 8` written for `u8` gives the goal -7 >= 0,
  which has no certificate. What stays trusted: that the second computation reads the declaration correctly.
- D-D23 (P3-W3). `size_of(T)` in a proof is the hidden parameter itself, with the facts 1 <= size <= 65536. Each call proves both for the
  size it passes. Reason: `requires n * size_of(T) <= 80` then works as any contract. Other choice: facts of the generator with no obligation.
  Consequence example: a record of 70000 bytes would break the bound and no check would see it.
- D-D24 (P3-W3, D-D9). A function that reads or writes values of T takes only `i64` or `u8`; one that uses only the size or a `Pool<T>`
  takes a record too. The compiler follows the calls between generic functions to decide. Reason: a record is not one word. Consequence
  example: `get(recs, 0)` is refused, while `room(recs)` and `recs.items[0].x` are accepted. An enum has a descriptor and `size_of`, but
  `Pool<E>` is refused: there is no way to write its elements yet.
- D-D25 (P3-W4). `trait Ord { fn lt(a: Self, b: Self) -> i64 ensures .. }` and `impl Ord for i64 { lt = lt_i64 }`: an impl names ordinary
  functions. The contracts of the trait are added to these functions, so the kernel proves them for each impl. The function has no `requires` of
  its own, and the same parameter names if the trait has contracts. Consequence example: `lt_i64` that returns 2 is refused at its `return`
  (`bad_gen_trait_impl`); if it had its own `requires`, a generic caller could not know it. An operation returns i64.
- D-D26 (P3-W4). An operation is called through a branch on the number of the type in the descriptor, or directly with one impl. Other choice:
  an indirect call. Consequence example: a call table needs one signature, and `lt(i64, i64)` and `lt(u8, u8)` have two.
  Operators are never mapped to a trait: `a < b` on a bounded T is refused too, and the message says to call the operation.
- D-D27 (P3-W5). `struct Pool<T> { used: i64, items: [T; 16] }` has fields `i64`, `[i64; N]` and `[T; N]`. `region a: Pool<u8>` takes no slot: the
  compiler places all these regions in one i64 region, and passing one passes its first word. Reason: a region number is fixed in the code,
  so one copy of code can reach two pools only inside one region. The `i64` fields come first, then the arrays of T packed by size.
  Consequence example: an index past `items` of one pool could reach the next pool and not trap by itself, so each index has its own
  check against N (at run time without the proof, `gen_pool_oob`) and the address has a proof obligation too (rule R16).

### Implementation notes (P3-W0)

- Before the change `gen_index_product` was refused: "index may be out of range for `v` (length 4096)", at `v[i * size]`. The lower bound
  `0 <= i * size` was proved already (D-P79), the upper bound had no certificate.
- Tests: `gen_index_product`, `gen_index_field` (`v[i * size + k]` with `k < size`, the field of a generic record), `bad_gen_index_product` (`i <= n`),
  `bad_gen_index_field` (`n * size <= len + 1`), `accept/r16_index`, the mutants `r16_no_mono`, `r16_off_by_one`, `r16_goal_as_hyp`, `r16_hyp_zero`,
  `r16_short`, `r16_wrap`, and two mutant kernels in `check_proof.sh`: without the bound of a partial product (accepts `r16_wrap`) and
  without the range check of I (accepts `r16_goal_as_hyp`, a proof that uses its own goal).
- Limits. n, size and i need a constant bound (2^24 or less), else the product may wrap and is opaque (D-P79). One product per obligation.

### Implementation notes (P3-W1 to P3-W5)

- Failures before the change: `gen_fn_i64_u8`, `gen_bad_op`, `gen_desc_mutant`: "3:7" or "3:8: expected `(`"; `gen_trait_ok`, `gen_trait_missing_impl`:
  "3:1: expected a declaration .. found `trait`"; `gen_pool_two_types`: the same with `struct`.
- `gen_trait_missing_impl.err` was written by hand with line 24; the call is on line 25 of the program. The number was corrected.
- `gen_desc_mutant` is a correct program. `check_proof.sh` builds seven generators that each write one wrong field (`desc-size`, `desc-align`,
  `desc-kind`, `desc-count`, `desc-payload`, `desc-number`, `desc-offset`); the kernel and the verifier must both refuse each. The images are in
  `golden/vfy/mutants/rux/desc_*.rl`.
- One copy of code: `gen_fn_i64_u8.rul` has one `Func pick`, called with descriptor 24 (`i64`) and 88 (`u8`).
- Fault of P3-W0 found by a random test: two functions with the same parameter names declared one product under two names, and the kernel took the
  first, so the second function was refused (`gen_index_two_fns`). It refused correct code; it accepted no wrong code. Fixed in `ob_mono`.
- Random test (not in the repository): 150 programs with random records, fields and pools of `i64`, `u8` and records, compared with a model: 150 right.
- Open: a wrong choice of descriptor at a call (that of `i64` for a `u8` argument) is seen by no check, only by tests; it is memory safe. A user
  index `v[i * size]` with `i` bound by `let` from another value may be refused: the producer of R16 looks for facts on the first name.
  No two type parameters, no element of T in a contract, no `Pool<Enum>`, no trait operation that returns `Self`.

## 12. The data types of Zig's standard library

The library is in `stdlib/zig/*.rux`. The reference is the std of Zig 0.14 (`BoundedArray`, `RingBuffer`, `LinearFifo` and `SegmentedList` are
not in the later 0.17). Each file is a module (`rux-modules.md`): `use zig.array_list as list { ArrayList }`. A module loads what it needs itself, so a program names
only what it uses, and `ord_asc`, `ord_desc` or `auto_key` when it needs that order or hash. The second column lists all files that are loaded.

| Zig | Files (after `panic`) | Names |
|---|---|---|
| `ArrayList`, `ArrayListUnmanaged` | `store array_list` | `ArrayList<T>`, `list::` |
| `BoundedArray` | `bounded_array` | `ba::` |
| `Deque` | `store deque` | `deque::` |
| `LinearFifo`, `RingBuffer` | `fifo`; `ring_buffer` | `fifo::`, `ring::` |
| `StaticBitSet`; `DynamicBitSet` | `bits bit_set`; `store bits dyn_bit_set` | `bitset::`, `dynbits::` |
| `std.sort` (insertion, heap, pdq, searches) | `store array_list ord ord_asc sort` (or `ord_desc`) | trait `Ord`, `sort::` |
| `HashMap`, `AutoHashMap` | `store key auto_key hash_map` | trait `Key`, `HashMap<T>`, `map::` |
| `ArrayHashMap`, `AutoArrayHashMap` | `store key auto_key table array_hash_map` | `ArrayHashMap<T>`, `amap::` |
| `StringHashMap`, `StringArrayHashMap` | `store bytes table string_map` | `StringMap<i64>`, `strmap::`, `Bytes<u8>` |
| `BufMap`, `BufSet` | the same, and `buf_map`, `buf_set` | `bufmap::`, `bufset::` |
| `EnumArray`, `EnumMap`, `EnumSet` | `bits enums` | `earr::`, `emap::`, `eset::` |
| `DoublyLinkedList`, `SinglyLinkedList` | `store doubly_linked_list`, `store singly_linked_list` | `dlist::`, `slist::` |
| `PriorityQueue`, `PriorityDequeue` | `store ord ord_asc priority_queue` or `priority_dequeue` | `pq::`, `pdq::` |
| `MultiArrayList` | `store ord ord_asc multi_array_list` | `multi::` |
| `?T`, `E!T` | `option`, `result` | `opt::`, `res::` |
| `math.Complex(f64)` | `complex` | `complex::` |
| `math.big.int` | `bytes big_int` | `BigInt<i64>`, `bigint::` |
| `time.epoch`, durations, `time.Instant` | `epoch`, `bytes duration`, `instant` | `epoch::`, `duration::`, `instant::` |
| `unicode` (UTF-8) | `bytes utf8` | `utf8::` |
| `hash.crc`, `crypto.hash.Md5`, `Sha1` | `bytes crc`, `bytes md5`, `bytes sha1` | `crc::`, `md5::`, `sha1::` |
| not in Zig: RFC 4648 base32 | `bytes base32` | `base32::` |
| `SemanticVersion`, `Uri` | `u64 bytes number`, then `semantic_version` or `uri` | `semver::`, `uri::` |
| `Random` over `DefaultPrng` (xoshiro256++) | `u64 bytes random`; `store array_list shuffle` | `rng::`, `shuffle::` |

`base64.rux`, `hex.rux` and `sha256.rux` existed before and are not changed.

### What is proved and what is only tested

- Proved by the kernel for each test program with a `.proved` file: every index of a region or of a field array is in range, every range given
  to a call is in range, and each `requires`. `check_rux.sh` also builds the program with no run-time index checks and compares the output.
- Not proved: that a container returns the right values. The tests compare it with Zig over thousands of random operations.
- Not proved: that two windows of `store_mem` do not overlap (see the gaps below).

### Decisions

- D-D28 (M0). The compiler reads and writes a byte of a generic element (`byte_at(p.items[i], k)`), and converts `i64(x)` and `T(w)` for a type
  parameter. The byte index is checked against `size_of(T)`. No kernel rule is added. Reason: a library could not move a record. Other choice:
  containers of `i64` and `u8` only. Consequence example: an `ArrayList` of a 24-byte record would have to be written again by each user.
- D-D29 (M0). The generator states a fact of an index check once in a function, and states the size and room facts again after 48 facts. Reason:
  the producer of R16 looks at the last facts only, and copies of one fact filled its list. Consequence example: the second `byte_at` in one
  function was refused although it was correct. The facts are the same as before, so nothing new is trusted.
- D-D30. Storage. Zig passes an allocator; Rux has none. A container that grows takes a window of one region, `store_mem`: it starts empty, grows
  with `grow`, up to 4194304 words (32 MB), and `store::deinit` frees it with `free` (it panics while a container still has a window). `deinit` of a container gives its window back to a list
  of free windows of that size. A container of fixed size is wholly inside its own region. Reason: a region number is fixed in the code, so
  one copy of generic code can serve many containers only inside one region (D-D27). Other choice: one region for each container.
  Consequence example: two `ArrayList<i64>` would need two copies of the code. The cost: the 32 MB are shared; a hash map, a list and a
  queue of 300000 entries each do not fit together, and `put` returns -1.
- D-D31. Results. 1 is done, 0 is "no value" (null in Zig), -1 is OutOfMemory or Overflow, a lower number is another error of the function.
  The value found is in a field (`p.item[0]`, `p.value`). Reason: a function returns one word. Consequence example: `list::pop(p)` returns 1
  and puts the element in `p.item[0]`; a caller that reads `p.item[0]` after a 0 reads the old element, as with an unchecked `.?`.
- D-D32. A broken precondition (an `assert` in Zig) ends the program with code 70 through `std::panic()`. Reason: Zig stops in its safe builds
  too. Other choice: `requires` on each function. Consequence example: `list::get(p, n)` with `n` from a file would need a proof by each caller.
- D-D33. `SegmentedList` is not provided. Reason: in Zig it exists to keep pointers valid while it grows; here a user holds an index, and an index
  into an `ArrayList` stays valid when it grows. Consequence example: nothing it does is missing except addresses, which Rux does not have.
- D-D34. There is no value as a type parameter, so the capacity of `BoundedArray` and `LinearFifo` (256 at most) and of `RingBuffer` (4096 at most) is
  given to `init`. Consequence example: `BoundedArray(u8, 300)` is a legal type in Zig;
  here `ba::init` with 300 returns -1 (Overflow), and the program must use `ArrayList<u8>`.
- D-D35. One type parameter (D-D20). Maps have keys `T` and values `i64`; `Result<T>` has an `i64` error code. Queues carry an `i64` with each key.
  Reason: a second parameter needs a fifth argument. Consequence example: a map to records keeps the records in an `ArrayList` and maps
  to the index. An order on records is made the same way: the field is the key, the index is the value.
- D-D36. `stdlib/hashmap.rux` is not used under the new maps; its method (open addressing, tombstones) is. Reason: its keys are spans of
  `std.io.in`, and it uses `loop` and `break`, which the proof does not cover. Consequence example: a map over it could not be proved.
- D-D37. The hash of a map is not Zig's (Wyhash). Reason: Zig says that the hash and the order of iteration are not fixed. Consequence example:
  `map::next` gives another order than Zig. `ArrayHashMap` and `StringMap` keep the order of insertion, equal to Zig, and `StringMap` serves
  `StringHashMap` too.
- D-D38. `PriorityDequeue`: `remove_index` and `update` differ from Zig 0.14 on purpose. Zig only moves the replacing element down. In a random
  test, 536 of 20000 dequeues gave a wrong order after one `removeIndex`. Here it moves up first, then down. Reason: the documented
  behaviour is an ordered queue. Consequence example: a scheduler that cancels a task would run a later task first. `std_dequeue_index` compares
  with a sorted list, not with Zig.
- D-D39. `big_int`: at most 4096 bits (128 digits of 32 bits). A larger result returns -1 and leaves 0. Reason: no allocator, and the size must
  be known. Consequence example: `2^4095` works and `2^4096` returns -1. `bitOr` in Zig 0.14 is wrong for some operands of opposite sign (40
  of 300 random pairs; `-aaaa...` in place of `-af43...`), and right in 0.17 for the pair tried; the reference computes `x + y - (x & y)`.
  Python agreed with this library on all 300. Not provided: the operations that wrap or saturate at a bit count, `toFloat`, the byte order functions.
- D-D40. `complex::` works on 256 numbered values in one `f64` region. Reason: a function returns one word, and a generic struct has no `f64`
  field. The square root is computed with integers and rounded as IEEE, because the x64 backend has no `sqrt`. Consequence example:
  `complex::mul(2, 0, 1)` is `c2 = c0 * c1`. The functions of `std.math.complex` that need `exp`, `log`, `sin` or `atan` are not provided.
- D-D41. Time. Zig's std has no calendar: `std.time.epoch` turns seconds after 1970 into year, day, month and time, and that part is provided. There
  is no date before 1970, no date to seconds, no zone, no week day. Reading a clock is I/O and is excluded. Consequence example: `epoch::day(0 - 1)`
  stops with code 70. `Duration` is a number of nanoseconds in an `i64` (292 years); Zig 0.17 uses 96 bits.
- D-D42. A string is a `Bytes<u8>` of at most 4096 bytes. Reason: a function cannot take a slice of an unknown region. Consequence example: hashing a
  longer text takes `init`, several `update` and `final`. `ArrayList<u8>` has no such limit.
- D-D43. Zig's behaviour is kept where it is odd but defined. `SemanticVersion` and the port of `Uri` accept `1_0` for 10, and the port `+80`,
  because `parseInt` does. Consequence example: `1_0.2_3.4` is version 10.23.4 in both.
- D-D44. base32 was in the request but Zig has none. It follows RFC 4648, strict (padding needed, unused bits 0, upper case); the expected
  output comes from the module `base64` of Python. Consequence example: `MZ======` is refused, as its unused bits are not 0.
- D-D45. The tables of crc and md5 are filled at run time. Reason: a constant data segment is not in the part of the language that the proof covers.
  Consequence example: changing the kind of crc costs 256 steps.
- D-D46. `Random` has no entropy source and no `floatNorm`, `floatExp`, `weightedIndex`. `float` equals Zig for each bit. Consequence example: the
  seed is always given by the caller, so a program gives the same numbers each time.
- D-D47. Tests. A `.proved` file asks for the proof and for the build without checks. Outputs in `.out` are
  written by `zigref/gen.sh` from Zig programs. Reason: `rulc` builds a program with run-time checks, without a word, when the proof does not cover
  it, so a passing run does not show a proof. Consequence example: a `break` in a library would remove the proof, and only `.proved` sees it.

### Limits a user meets

- `&&` and `||` run both sides (D-P64). `if op == 6 && next() == 0` calls `next()` each time.
- At most 8 generic structs and 16 regions of them in one program. One impl of a trait for a type: `ord_asc` or `ord_desc`, not both.
- Maximum counts: `ArrayList<i64>` 1048576, `HashMap` 400000, `ArrayHashMap` 262144, `StringMap` 131072, a list 524288 nodes, a sort 1000000.
- A list is new when its region is 0: read `dlist::first(p)`, not `p.first`, which is 0 and not -1 before the first insertion.
- After `dlist::concat(p, q)` the nodes of `q` have new numbers in `p`; Zig keeps the addresses.

### Gaps

- No milestone needed a new kernel rule, and the kernel file is unchanged.
- Windows. Since B4 (`chore-plan.md`) a window belongs to an `opaque` `Block`, and `store::get` checks its index against the window and against the
  length of `store_mem`, at run time: a container cannot reach the window of another one. That windows do not overlap is not proved. To prove it, the kernel would need a rule about a table of disjoint ranges: from `lo_i <= x < hi_i`, `lo_j <= y < hi_j`
  and `i != j` in a table with `hi_k <= lo_(k+1)`, conclude `x != y`. The table changes at run time, so an invariant over a region is needed first.
- An enum member as an index (`p.items[Color.red]`) is refused by the generator, which does not know its value. `earr::key(p, Color.red)` works.
- When the scope of an `i64` `var` ends, the compiler may give its place to an `f64` local, and the verifier refuses the program
  (`LocalTypeMismatch`). It is safe but refuses correct code. The library avoids it (`rng::float_zeros`); the compiler is not changed.
- `loop`, `break`, `switch` and constant data are not covered by the proof. An enum with data (`Option { none, some(i64) }`) is therefore not used
  for `Option` and `Result`.
- `Uri`: no `resolve_inplace` (a relative link against a base). `unicode`: no UTF-16 and no WTF-8.

### Review against Zig 0.14.1

61 edge tests (`std_edge_*`) compare the types with programs built with Zig 0.14.1 (base32: with RFC 4648). Nine failed; the modules were fixed:

- `ba::insert` and `ba::open` with an index past the length return -1 (Zig: `error.Overflow`); they stopped the program. An index below 0 still stops it.
- `ring::read_some` on an empty buffer stops the program (Zig: `assert`); it returned an old byte and made the length wrong.
- `epoch::year` is right up to the end of the year 65535; its loop bound stopped it for late years.
- `bigint::set_string` and `bigint::to_string` return -3 for a base outside 2..36 (Zig: `error.InvalidBase`), `bigint::sqrt` returns -2 for a
  negative number (Zig: `error.SqrtOfNegativeNumber`); they stopped the program.
- `sort::heap`, `sort::pdq` and `sort::binary_search` leave equal elements in the order, or at the index, of Zig 0.14.

Differences that stay, and that no decision above covers:

- `sort::pdq` changes to heap sort after about log2(n) unbalanced partitions, Zig 0.14 after about n. The result differs only in the order of equal
  elements, for an input made to be unbalanced. Taking Zig's limit would allow quadratic time.
- `ring::init` refuses a capacity of 0; Zig accepts it, and a write then divides by 0.
- Zig 0.14 has no `Deque`; `deque::` is compared with a dynamic `LinearFifo`.
- Not provided (most used of the missing functions, not a full list): `sort.block`, `equalRange`, `partitionPoint`; `getLastOrNull`, `insertSlice` and
  `replaceRange` of the lists; slice reads and writes of `LinearFifo` and `RingBuffer`; the iterators of a bit set over unset bits or backwards;
  `complement` and `xorWith` of `EnumSet`; `fetchPut` and `fetchRemove` of `EnumMap`; `EnumMultiset`; `clone` and `putNoClobber` of the maps, `sort`
  of `ArrayHashMap`; `resize`, `sortSpan` and `sortUnstable` of `MultiArrayList`; `popCount`, `fits` and `bitCountTwosComp` of a big integer; `peek`
  of `Utf8Iterator`; `SemanticVersion.Range`; `addSlice` and `fromOwnedSlice` of `PriorityQueue`.

### Excluded

`std.mem.Allocator` and all allocators (D-D30), threads and atomics, files, network, process, clocks and entropy (I/O, not data types).

### Implementation notes

- Red tests before the code: M0 6 and 3 proof fixtures, M1 22, M2 12, M3 11, M4 12, M5 14; all failed, those of M1 to M5 because the library file did not exist.
- Expected texts written by hand and corrected after the first run with the library (the test commits hold the corrected form): positions or names in `.err` of
  `std_err_list_type`, `std_err_fifo_elem`, `std_err_ring_byte`, `std_err_dynbits_elem`, `std_err_map_key`, `std_err_strmap_key`, `std_err_complex_int`,
  `std_err_random_elem`, `std_err_utf8_byte`, `std_err_semver_kind`. In each the program was refused for the reason expected. No test that existed before
  was changed.
- Tests that used `&&` with a call, a raw `p.first`, or a call with 5 arguments were changed too; no `.out` was edited to match Rux.
- The kernel refused two real mistakes: `at + 2 < 256` as a guard in `sort`, which wraps for a large `at`, and a missing `0 <= i` in `semver::parse`.
- Outside the repository: 100000 entries in a hash map, a list and a queue together; 262144 entries in an `ArrayHashMap`; `pdq` and `heap` on 1000000
  random, falling, rising and 4-valued elements.

## 13. Array fields in a record

`record File { size: i64, name: [u8; 16] }`, as `struct { name: [u8; 16] }` in Rust and `struct { name: [16]u8 }` in Zig. An element is read and written
as `files[i].name[j]` (a region of records) or `f.name[j]` (a record value).

### Decisions

- D-D48. A field type may be `[ty; N]`, `ty` one of `i64 u8 bool f64`, `N` an integer literal from 1 to 65536 (the limit of a generic struct). An array of
  records and an array of arrays are refused; a record inside a record may have arrays. Reason: the element types are those of a module-level array
  (`rux-types.md` A1), so an element needs no second path. Other choice: arrays of records. Consequence example: `pts: [Pt; 4]` stops with "the elements
  of an array field are i64, u8, bool or f64, not `Pt`"; the program keeps the points in a region of `Pt` and an index in the record.
- D-D49. Layout and alignment. Fields stay in the order of the declaration and each starts at a new cell of 8 bytes. `[i64; N]` takes N cells; `[u8; N]` and
  `[bool; N]` take one byte for each element, rounded up to whole cells. Reason: a scalar field already takes one cell, a record without arrays keeps its
  layout and its bytes, and a cell belongs to one field only. Other choices: one cell for each `u8` (16 bytes of name would take 128), or arrays after the scalars as
  in D-D27 (the order would differ from the text). Consequence example: in `{ size: i64, name: [u8; 13], mode: i64 }` `size` is cell 0, `name` cells 1 and 2 with
  3 bytes unused, `mode` cell 3. A write of `name[12]` reads and writes cell 2 only, so it cannot change `mode`.
- D-D50. `[f64; N]` is in a second region of type `f64` that the compiler declares: one for each region of records, one for each record value, moved together
  with the first. Reason: a load must have the type of its region, and there is no instruction that turns the bits of an `i64` into an `f64`; a new opcode is
  excluded (D-T4). Other choice: refuse `f64`. Consequence example: `region ps: P slot 0 len 2` with `w: [f64; 4]` uses slot 0 and one free slot, so such a region has a fixed
  `len`, and `new`, `grow`, `move`, `send` and the others are refused for it: `new(ps, 2)` would clear the integers and keep the old numbers of `w`. A function
  with an `effects` clause cannot use the `f64` field, because the clause cannot name the second slot. The other fields have none of these limits.
- D-D51. Element access and the guard on j. The kernel gets four goals: `0 <= j`, `j <= N - 1`, and for the first cell c of the field `0 <= c`, `c + w <= length`,
  with w the cells of the field. The two on j are those of a module-level array, with the same message; no kernel rule is added. For `[i64; N]` in a region the third and
  fourth are the ones of the region access itself, at cell `c + j`, so a stored value can be known afterwards and read in a contract. A guard is any fact
  on j: `while j < 16`, `if 0 <= j && j < 16`, `requires 0 <= j && j < 16`. Reason: the check against N must be separate from the one of the region. Other choice: only the
  check of the region. Consequence example: `files[1].name[16]` is inside the region, it is the `size` of `files[2]`; without the check on j the program would change it and
  nothing would stop. Without the proof the check runs and the program ends with exit code 63; a literal index past N is a compile error.
- D-D52. What is trusted. The generator, not the kernel, concludes that cell `c + (j >> 3)` is in the region from `0 <= j < N` and `c + w <= length`. Other choice: a goal on
  `c + (j >> 3)`. Consequence example: a fault that gives `[u8; 9]` one cell in place of two is not seen by the kernel. It is seen by the tests, and the access
  still has the run-time check of the region, so memory outside the region is never reached.
- D-D53. A record literal gives an array field as `[e; N]` or `[a, b, ..]`, with exactly N elements of the element type, as Rust does. `[0; N]` costs nothing, because a new
  record is zero. Another repeated value is written cell by cell, up to 512 cells; above that the compiler asks for a loop. Reason: D-D4 and `K_RC20` ask for
  every field. Consequence example: `name: [u8(1), u8(2), u8(3)]` for `[u8; 4]` is refused; Zig and Rust refuse it too.
- D-D54. An array field is not a value: no `p.name = q.name`, no array parameter. The record moves with its arrays, and is not usable after. Reason: `rux-types.md` A2 and D-D4.
  Consequence example: copying a name takes a loop over j.
- D-D55. A record with an array field is not a type argument (`Pool<File>`, `size_of(File)`). Reason: the type descriptor lists scalar fields, and the verifier computes it
  again (D-D21), so it would need a new form in both. The table holds such a record with no fields, and nothing refers to it. Consequence example: `ArrayList<File>` is refused; the list
  holds indexes into a region of `File`.
- D-D56. `File.name` as a constant is the byte offset in the layout of C, as for the other fields: an array has the alignment of its element. The assembler reads
  `name: u8*16` in a `record` line; no opcode and no byte of an image changes. Reason: these constants describe data from outside. Consequence example: in
  `{ a: u8, name: [u8; 5], b: i64 }` `P.name` is 1 and `P.b` is 8, while in a region of `P` `name` is in cell 1.
- D-D57. `r.name[j] @bound(N)` is refused, as for a field of a region of records (`K_RC10`). An element of a `u8`, `bool` or `f64` array, or of any array of a record value, is not
  read in a contract. Reason: the kernel has no value for them. Consequence example: `requires ps[0].name[1] == u8(1)` is refused; the caller passes `i64(ps[0].name[1])` as a parameter.

### Limits

- `ps[i].big[j]` on an `i64` array with both indexes variable is proved up to 46340 elements (measured; the search for a certificate stops there), and a region up to 2^24
  cells. A larger one is refused by `rulc` with "index may be out of range", although it is correct. A `u8` array has no such limit below 65536.
- `r.c[j] += u8(1)` is refused, as for a module-level `u8` array: arithmetic is on `i64` and `f64`.

### Implementation notes

- Red tests before the change: `rec_arr_rw`, `rec_arr_oob`, `rec_arr_oob_run`, `rec_arr_oob_const`, `rec_arr_two`, `rec_arr_move`, `rec_arr_nested_refuse`, `rec_arr_nested_refuse2`: 0 pass, 8 fail, each with "expected a name" at the `[`.
- `rec_arr_oob.verr` was written by hand as "index may be out of range"; for an index that is a name the message is "index `j` may be out of range", as for a module-level
  array (checked with the same program on a `[u8; 16]`). The new expected text was corrected; no text that existed before was changed.
- Random test (not in the repository): 1860 programs with random records, nested records, literals, moves and calls, compared with a model, with and without the run-time checks: 1860
  right, and in the programs with an array field the versions with `j <= N` and with `i <= n` were refused. Compilers with one fault (cells rounded down, wrong offset of
  `f64`, goal on j or on the cell too weak) were each caught by it.

## 14. One declaration form: `struct`

`struct Pt { x: i64, y: i64 }` and `struct Str<T> { len: i64, items: [T; 8] }` are the same declaration, with and without a type parameter. A field may have any
struct type: `struct File { size: i64, name: Str<u8>, at: Pt }`. Sections 1 to 13 were written before and say `record` for a struct without a type parameter;
where they differ from this section, this section holds. In this section a struct is "bound" when it holds, at any depth, a struct with a type argument.

### Decisions

- D-D58. One form. `struct NAME { .. }` or `struct NAME<T> { .. }`, with no or one type parameter. Reason: the two words described one idea, and a field of the type `Str<u8>` was not
  possible in either. Other choice: keep `record` for the layout and `struct` for the generic form. Consequence example: `struct F { n: i64 }` followed by `struct F<T> { n: i64 }`
  is refused, "this name is taken", because a type has one name whatever its form.
- D-D59. The word `record` is removed in the same step, not kept as an alias. Reason: every use in the tree is changed in the same commit, the compiler and its seed use none, and an alias would keep
  two spellings that no test needs. Other choice: accept `record` for one step. Consequence example: `record Pt { x: i64 }` stops with "`record` is not a word of Rux any more, write
  `struct NAME { .. }`". `record` in a `.rul` file is a word of the assembler and stays: `struct Pt { .. }` is still lowered to `record Pt { .. }`. `record` as a name of a variable
  is still allowed.
- D-D60. The order of struct declarations is free, and a field type that does not exist is an error of the compiler. Reason: a cycle through a second struct can only be written if a struct may name a later
  one, so it could not be refused with its own message before. Other choice: declare before use. Consequence example: `struct F { s: Nope }` stops at `Nope`; before, `rux` accepted it and the assembler
  stopped later at a line of the lowered text. A region still comes after its struct.
- D-D61. A cycle is refused at the field type that closes it: "a struct cannot contain itself, directly or through another struct". Reason: a nested struct is stored in its parent, so the size would be infinite;
  Rust and Zig refuse it too, and Rux has no pointer field that would end the chain. Consequence example: `struct Node { v: i64, next: Node }` is refused; the program keeps `next: i64`, the index of
  a node in a region of `Node`.
- D-D62. Layout. A nested struct takes a contiguous run of whole cells of 8 bytes in its parent, in the order of the declaration; every field starts at a new cell (D-D49), so every struct has the
  alignment 8. Reason: it is the layout of nested records without a change, no existing byte moves, and a struct has the same inner layout wherever it is. Other choice: the layout of C with smaller alignments. Consequence
  example: in `File { size: i64, name: Str<u8>, mode: u8 }` `size` is cell 0, `name.len` cell 1, `name.items` cell 2 and `mode` cell 3.
- D-D63. Layout of a struct with a type parameter: first the cells that do not depend on T in the order of the declaration (as in D-D27), then the arrays of T, then the nested structs `G<T>`. When such a
  nested struct exists, the arrays of T are counted as a multiple of 8 elements. Reason: the function that takes the struct is compiled once for all T, so an offset must be a constant plus a constant
  multiple of the size of T; rounding up bytes is not of this form. Other choice: compile the function for each T. Consequence example: in `Outer<T> { xs: [T; 5], in: Inner<T> }` with T = `u8`
  `in` starts 8 bytes after `xs`, not 5, and with T = `i64` 64 bytes after, not 40.
- D-D64. Access. `region[i].inner.field`, `region[i].inner.items[j]` and, when T is a struct, `region[i].inner.items[j].f`; on a value `f.inner.field` and `f.inner.items[j]`. The depth is free.
  Reason: it is the form of the nested records and of the array fields. Consequence example: `files[1].name.items[0] = u8(65)` writes one byte of one name.
- D-D65. A nested struct with a type argument is passed whole to a function that takes that type, by reference: `str::push(files[i].name, u8(65))`. Nothing is moved. Reason: this is how a region
  `s: Str<u8>` is passed (D-D21), so a library works on a field without a change. It is not a value by itself: `let g = f.name` and `files[0].name = files[1].name` are refused. Other choice: a partial move, which
  leaves a struct with a hole. Consequence example: `str::push(f.name, c)` twice adds two bytes to the same `f`; after `let g = f` it is refused, `f` was moved.
- D-D66. Storage. Bound structs, both regions and values, are in the memory region the compiler already keeps for generic structs; `region files: File len N` has no `slot`. Structs that are not bound keep their own
  region and their exact output. Reason: a function that takes `Str<u8>` gets an address in that one region (D-D21), so the field must be there. Other choice: put every struct there, which changes every existing
  expected output. Consequence example: `region files: File slot 0 len 4` stops with a message that says to leave out `slot`; the assembler text of a program with only `struct Pt` is the same byte for byte as before.
- D-D67. Moves. A bound value is move-only as the others (D-D4). The move copies its cells: up to 32 one by one, above that in a loop; a new literal clears the place first. Reason: the values share a
  region, so the region cannot be handed over. Other choice: one region for each value, which a function that takes `Str<u8>` could not address. Consequence example: moving a struct with `big: [i64; 1000]`
  and a `Str<u8>` costs about 1000 loads and stores; the same struct without the `Str<u8>` moves in one instruction.
- D-D68. Checks and goals. An index into a region of bound structs gives the goals `0 <= i` and `i <= N - 1`, an index into an array field `0 <= j` and `j <= M - 1`, and the access itself the goals of the shared region
  (rux-types.md A1, A3; D-D48, D-D51). No kernel rule is added. The generator forgets what it knows about the shared region when a bound value is made, moved, returned or given to a call. Reason: these copies are made
  after the obligations are written, so the generator does not see them. Consequence example: `let g = F { n: 9, .. }` then `let k = g` then `fs[k.n].n` is refused; with `if 0 <= k.n && k.n < 4 { .. }` around it, it is accepted.
- D-D69. What is trusted. As in D-D52 the generator, not the kernel, knows that `i * stride + offset` is the field of element i. Consequence example: a wrong stride that stays in the shared region would change
  another field, and the kernel would not see it; the random test below is the check for that.
- D-D70. A bound struct has no byte offsets: `File.name` as a constant is refused. Reason: these constants describe data from outside in the layout of C (D-D56), and the assembler has no line for a struct
  with a type parameter. Consequence example: `struct Hdr { a: u8, b: i64 }` still gives `Hdr.b` = 8; add a `Str<u8>` field and `Hdr.b` is an error.

### Limits

- At most 16 structs without and 8 with a type parameter, 64 fields in the structs with one, 32 declarations, one type parameter.
- An array of structs is only `[T; N]` in a struct with a type parameter; `[Pt; 4]` as a field is still refused (D-D48). In a literal such an array is `[0; N]`.
- A type argument is `i64`, `u8` or a struct of scalar fields: `Pool<File>` is refused when `File` holds an array or a struct with a type argument (D-D55), and so is `Str<Str<u8>>`.
- A bound value is not used by a worker, a coroutine or a function that calls itself, as before for every struct value.
- Some messages still say "record" for a struct (for example "use of a record value that was moved"). They are the text of existing expected outputs, which this step does not change.

### Implementation notes

- Red tests before the change: `struct_nested_rw`, `struct_generic_field`, `struct_cycle_refuse`, `struct_cycle_refuse2`, `struct_record_keyword`, `struct_nonparam_move`: 0 pass, 6 fail.
- The three red tests that run gave their result as the value of `main`, which goes to stdout and not to the exit code, and an exit code above 63 is cut to 63. They were corrected to `sys_exit(run())` and
  `sys_exit(run() - 64)`; the totals they check (49, 73 and 124) are the ones written before the change.
- Random test (not in the repository): 2000 programs with random structs of both forms, nested in each other, in regions and as values, with literals, moves, calls and generic functions, compared with a model:
  2000 right. With the proof kernel 133 of 150 were accepted and right; 17 were refused with "more than 4096 obligations", an existing limit of the kernel.
