# Rux data types: plan (status: proposal, not started)

Status: proposal. This plan extends `rux-types.md`, which covers tagged unions, fixed arrays and records. It adds what
Rust and Rattle offer that Rux lacks, and fixes the order, the decisions and the gates. Nothing here changes code.
Each step is gated like the I/O work: red tests first, then the change, then the gates in section 8.

## 1. Goal

Programs can model real data (records, variants with data, optional values, results) and the proof kernel still
accepts only what is memory safe. Every new type lowers to regions, so the existing bounds, typestate and region size
checks keep applying. A new type adds no new trusted rule unless a decision in section 5 says so.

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

## 3. What Rust and Rattle do, and what Rux takes

| Feature | Rust | Rattle | Rux plan |
|---|---|---|---|
| Structs as values | yes, owned, copied if `Copy` | yes, linear unless `Drop` | move-only values in phase 2 (D-D4) |
| Enums with data, `match` | yes, must be exhaustive | yes, a linear arm must take its fields | phase 1, exhaustive `switch` (D-D5) |
| Fixed arrays `[T; N]` | yes | yes | phase 1, as `rux-types.md` T3 |
| `Option`, `Result` | library enums, `?` sugar | library enums | library over enums, `?` deferred (D-D8) |
| References `&`, `&mut` | yes, checked by borrow checker | yes, `&` and `&mut`, checked and proved | no references as values (D-D3) |
| Heap, `Box`, `Vec` | yes | `Vec` is a library type with contracts | no heap objects; pools of indices and growable regions |
| Recursive types | through `Box` | yes | not in v1; trees are pools (D-D2) |
| Generics | yes, monomorphised | yes, compiled once | phase 3, monomorphised (D-D9, D-D11 to D-D13) |
| Drop and destructors | yes | yes, a linear type has no implicit drop | `drop` is an explicit region operation, no user destructor |
| Proof of memory safety | borrow checker, unsafe is trusted | proofs per function, unsafe is proved | kernel and vfy on regions, no unsafe in Rux |

Rattle's useful lesson for Rux: a linear value must be consumed exactly once, and an arm that does not consume its
fields is an error. Rux's typestate (`owned`, `leased`, `moved`, `dropped`) already gives this for regions. The plan
extends it to values that live in regions.

## 4. Decisions

Each decision is recommended. The consequence example shows what goes wrong with the other choice.

- D-D1. Scope order: enums with data and fixed arrays first (phase 1, `rux-types.md` T2 and T3), records as values
  second (phase 2), generics third (phase 3), then the library types (phase 4), which use generics. Reason: the proof kernel needs a tagged formula tree first. Other
  choice: records first. Consequence: a record value needs a copy or move rule before any proof uses it, so the kernel
  work would wait longer.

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

- D-D9. Generics are in scope, as phase 3. Reason: the library types in phase 4 (`Option<T>`, `Result<T, E>`,
  typed vectors and maps) are not useful without them. Other choice: keep three copies of each type. Consequence:
  three copies of `Option` for `i64`, `u8` and a record would triple the code to maintain and to prove.

- D-D11. Generic code is monomorphised at lowering: each instantiation is its own function with its own proof. Reason:
  a region's layout depends on its element type (`i64` is 8 bytes, `u8` is 1), and the kernel has no type parameter.
  Other choice: compile once, as Rattle does, with the element size passed as a value. Consequence example: a
  `get<T>(v, i)` compiled once reads 8 bytes per element; called with `T = u8` it reads the next 7 bytes of the
  neighbouring element and returns a wrong value, with no error. Per-instance copies read exactly one byte.

- D-D12. A type parameter has no trait bounds in v1, so a generic body may only load, store, pass and return values of
  type `T`. Arithmetic, comparison and `==` on `T` are refused at the definition. Reason: without traits the body cannot
  assume an operation exists for every `T`. Consequence example: `fn max<T>(a: T, b: T) -> T { if a < b { b } else { a } }`
  is refused once, at the definition, not once per instance. Without this rule, the error would show up only for the
  types that the body happens to be used at.

- D-D13. Each generic declaration may have at most 16 instances in one program; the 17th is a compile error. Reason:
  each instance is a copy of code and a separate proof, so an unbounded count makes compile time unbounded. Other
  choice: no limit. Consequence example: a recursive generic that instantiates itself with a larger type each step would
  never finish; the limit turns that into a clear error.

- D-D10. Each new construct gets its facts from the generator, and each fact is listed in `rux-proof.md`. For a tag
  test, the arm gets the fact `tag == k`. For a payload read, the fact is the arm's variant. Reason: without the fact
  the kernel refuses correct code; with a wrong fact it accepts wrong code. Other choice: no facts, so every arm must
  be proved by hand. Consequence: `match` on a 10-variant enum becomes 10 proofs without the fact.

## 5. Phases and gates

Each step: red tests first, then the change, then the gates in section 8. A step that breaks an existing test stops
and the cause is written here before the next step.

- P1 (enums with data, fixed arrays). Follows the plan in `rux-types.md` section 7 (steps W1 to W6). Red tests from
  section 6 of that file. No new step is added here.

- P2 (records as values, D-D4).
  - P2-W1: red tests `rec_value_rw` (exit: a field written through a value and read back), `rec_move`
    (a moved record is not readable: compile error), `err_rec_use_after_move` (refused).
  - P2-W2: a record value is a region slot. `let`, passing and returning move it. Gate: the three tests above.
  - P2-W3: field access on a value lowers to the same offset as `hdrs[i].field`. Gate: `rec_field_rw` (from 3c59014)
    still passes, and a new test with a value and an element access give the same result.

- P3 (generics, D-D9, D-D11 to D-D13).
  - P3-W1: red tests `gen_fn_i64_u8` (one generic function used at `i64` and `u8`, exit code), `gen_bad_op` (`<` on
    a type parameter is refused at the definition), `gen_instance_limit` (17 instances refused).
  - P3-W2: monomorphisation at lowering. Each instance gets its own function name and its own proof facts. Gate: the
    first test passes with the layout of each instance, and `gen_bad_op` is refused with its `.err` text.
  - P3-W3: generic declarations `struct Pool<T>`. Red test `gen_pool_two_types` (exit code for `i64` and `u8`).
  - P3-W4: instance limit. Gate: `gen_instance_limit` refused.

- P4 (library types, uses P3).
  - P4-W1: `Option<T>` and `Result<T, E>` in `packages/`. Red tests: `opt_some_none` (exit code), `res_err_path`
    (exit code).
  - P4-W2: a `match` over `Result` that misses `Err` is refused (D-D5).

## 6. Red tests (phase 2 and 3)

| Name | Kind | Expected |
|---|---|---|
| `rec_value_rw` | run | a record value is written, read back, exit code matches |
| `rec_move` | run | a record moved to a second `let` is readable there |
| `err_rec_use_after_move` | compile error | reading the first `let` after the move is refused |
| `enum_missing_arm` | compile error | a `match` without `Tail` and without `_` is refused |
| `enum_wrong_payload` | compile error | a payload read in the wrong arm is refused (D-D6) |
| `gen_fn_i64_u8` | run | one generic function used at `i64` and `u8` gives the right results at both |
| `gen_bad_op` | compile error | `<` on a type parameter is refused at the generic definition |
| `gen_instance_limit` | compile error | the 17th instance of one generic is refused |
| `gen_pool_two_types` | run | a generic `Pool<T>` used at two types, exit code matches |
| `opt_some_none` | run | `Option<i64>` built and matched in both arms |
| `res_err_path` | run | `Result<i64, i64>` error path returns the error code |

## 7. Memory safety

- Every value lives in a region or is a scalar. A new construct cannot create a pointer.
- Each misuse is a compile error, a vfy rejection, or a bounds trap (71). Each gets a negative test.
- New vfy mutants: a tag out of range, a payload read in the wrong arm, a moved record read.
- Existing mutants do not change. A change to an existing mutant needs a reason written here.

## 8. Gates

Same set as for the memory-safety work: `bootstrap.sh` (stage 2 equals stage 3), `tests/attack/run.sh`,
`tests/attack_div/run.sh` (only `refuse_ffitrust_01_memsetlen` may fail), `check_proof.sh` (fail 0), `check_vfy`,
`check_x64`, `check_cli`, `check_m7`, `check_rux` (the known failure `verr_kernel_mask1` is reported separately), and
the shared tests. A new gate is added only when a step needs one, and it is written in this section.

## 9. What is not verified

- Layout on aarch64, macOS and Windows. Only x86_64 Linux is gated.
- Performance of `match` on large enums. No measurement exists.
- The `?` operator is not designed here (D-D8). Generics (D-D9, D-D11 to D-D13) have no trait bounds in v1, so
  operations on a type parameter are not designed; that needs a later decision.
- Whether the proof kernel's facts for tags (D-D10) are complete. Each fact needs a kernel test before it is used.

## 10. Open questions for the user

1. Phase 2 (records as values): approve before P2-W1 starts?
2. `Option` and `Result` in the library (D-D8): approve the library form?
3. Generics (D-D11 to D-D13): approve monomorphisation and the limit of 16 instances per generic declaration?
4. Generics and traits: is a trait system (operations on `T`, such as `<` or `==`) needed for the library types in
   phase 4, or is the v1 rule (no operations on `T`) enough?
