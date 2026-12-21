# Rux value types: records, tagged unions, fixed arrays (design, status: proposal)

Status: proposal. No code changes in this document. Implementation starts after the user approves the
decisions in section 5. This is a change to the core language, so it is gated like the I/O work.

## 1. Current state (verified on develop)

- Scalars: `i64`, `u8`, `f64`, `bool` (mask). Region element types.
- `record NAME { f: ty, .. }` gives field offsets only (highlevel.md:218). A record is not a value: there is no `let r: NAME`.
- `enum NAME { a, b }` gives integer constants (`NAME_a`), used by `switch`. Members carry no payload.
- No tagged union with payload, no fixed-size array value, no recursive type.
- Values live in regions (`r[i]`, `RegionLoad`/`RegionStore`), with typestate (Owned, Leased, Moved) checked by vfy.

## 2. What the proof kernel needs (biz/ plan, K1 to K3)

- A proposition is a tree: `Atom(op, lhs, rhs)`, `And`, `Or`, `Not`, `Forall`. It needs a tagged union with payload.
- A certificate is a list of coefficients (Farkas). It needs a fixed or growable array of i64.
- The kernel reports an error: a result with a payload (error code and position).

## 3. Options and recommendation

### T1. Records as values

- `let p: Acct = ...`; `p.balance` lowers to a `RegionLoad` at the record's offset; `p.balance = e` to `RegionStore`.
- A record value is a region slot. Passing it moves it (typestate `Moved`), as Rul does. No implicit copy.
- Recommended: move-only in v1. Copy is a later decision.

### T2. Tagged unions with payload

- `enum Prop { Atom(i64, i64, i64), And(i64, i64), Not(i64), True }`.
- Layout: a tag word, then the largest payload. A `switch` on the tag selects the arm, the same way the current enum constants work.
- Recommended: no recursive types. A tree is a pool: nodes are records in one region, and children are indices (`i64`). This is how the rest of selfhost stores trees (rux.rux node tables), so no new layout rule is needed.

### T3. Fixed-size arrays

- `a: [i64; N]` with `N` a compile-time constant. Indexing `a[i]` lowers to `RegionLoad`. Bounds are checked by vfy (LoopBound or an explicit guard, as today).
- Recommended: a sugar over a region of N slots. No growable vectors in the core (`vec` stays in stdlib).

### T4. Results

- `enum Res { Ok(i64), Err(i64) }` is T2. No separate mechanism.

## 4. Lowering and verifier

- No new Rul opcode. All three types lower to regions and the existing `RegionLoad`/`RegionStore`/`RegionMove`.
- Memory safety comes from the existing rules: bounds (vfy), typestate (move, leased, owned), and the region size proofs.
- A new misuse must be a compile error or a vfy rejection. Each one gets a negative test (section 6).

## 5. Decisions the user must approve

- D-T1. Records are move-only in v1 (no implicit copy).
- D-T2. No recursive types; trees are pools with index children.
- D-T3. Arrays are fixed-size with a compile-time N; no growable arrays in the core.
- D-T4. No new opcode. If one becomes necessary, stop and report (same rule as coroutine v2).

## 6. Red tests to write first (W1)

| Name | Kind | Expected |
|---|---|---|
| `rec_field_rw` | run, exit 12 | record field write then read |
| `rec_move` | run, exit 7 | a record passed to a function is moved |
| `err_rec_use_after_move` | compile error, exit 1 | use after move is refused |
| `enum_payload_match` | run, exit 9 | tag selects the arm; payload read |
| `enum_bad_arm` | compile error, exit 1 | an arm name not in the enum is refused |
| `arr_index_rw` | run, exit 15 | fixed array write then read |
| `err_arr_oob` | compile error or vfy rejection, exit 1 | constant index past N is refused |
| `pool_tree_sum` | run, exit 21 | a tree stored as a pool sums its leaves |

## 7. Gates

- W1: the eight tests above are red for their stated reasons; `check_rux` reports exactly eight failures.
- W2: types parse and check; the compile error tests pass.
- W3: records (T1) run; their tests pass.
- W4: tagged unions (T2) run.
- W5: fixed arrays (T3) run.
- W6: all tests pass; `check_rux` zero failures; bootstrap stage 2 == stage 3; check_x64 291/0, check_vfy 217/0 and 684/0, check_cli 115/0, check_summary 0 different, check_bench 83/0, tier0 30/0 and 20/0, check_issue 199 same, 47 different (baseline).
- Any step that changes an existing golden stops and is recorded before the next step.

## 8. What is not verified

- The layout of tagged unions on aarch64, macOS and Windows (only x86_64 Linux is gated).
- Performance: a record in a region costs a load per field; no measurement exists yet.
