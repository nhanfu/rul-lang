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

## 5. Scope and phases (narrowed for the biz proof kernel)

Phase 1 is T2 (tagged unions with payload) and T3 (fixed arrays). Phase 2 is T1 (records as values), and it
starts only if the kernel code is hard to read without it. T4 is T2 used for results; it needs no separate work.

Reason for the order: the Farkas kernel (biz K1) needs a formula tree and a coefficient list. Ledger state can
be a flat region in phase 1, as selfhost already does for node tables.

## 6. Decisions (recommended; each needs the user's approval before its step starts)

- D-T1. Records are move-only in v1 (no implicit copy). Status: recommended, phase 2.
- D-T2. No recursive types; a tree is a pool of nodes in one region, children are indices. Status: APPROVED by the user, phase 1.
- D-T3. Arrays have a compile-time size N; no growable arrays in the core (`vec` stays in stdlib). Status: APPROVED by the user, phase 1.
- D-T4. No new Rul opcode. If one becomes necessary, stop and report, as for coroutine v2. Status: APPROVED by the user, all phases.

## 7. Plan with gates

Every step: red tests first, then the change, then the gates. A step that breaks an existing test stops, and the
cause is written here before the next step.

- P1-W1. Red tests for phase 1 (table below). Gate: each fails for its stated reason; `check_rux` reports exactly those failures; all other tests stay green.
- P1-W2. Parse and check the tagged union and the fixed array types. Gate: the two compile-error tests pass with their `.err` text.
- P1-W3. Tagged unions lower to a tag word plus payload in a region; `switch` on the tag. Gate: `enum_payload_match` exit 9, `enum_bad_arm` refused.
- P1-W4. Fixed arrays lower to a region of N slots with bounds. Gate: `arr_index_rw` exit 15, `err_arr_oob` refused.
- P1-W5. Pool trees: `pool_tree_sum` exit 21 (uses W3 and W4). Gate: passes.
- P1-W6. Close-out. Gate: `check_rux` zero failures; bootstrap stage 2 == stage 3 with sizes recorded; check_x64 291/0; check_vfy 217/0 and 684/0; check_cli 115/0; check_summary 0 different; check_bench 83/0; tier0 30/0 and 20/0; check_issue 199 same, 47 different (baseline). No golden changed except new ones.
- P2 (only after P1 passes and the user approves). Records as values: `rec_field_rw`, `rec_move`, `err_rec_use_after_move`, with steps P2-W1 to P2-W3 in the same pattern.

## 8. Red tests for phase 1

| Name | Kind | Expected |
|---|---|---|
| `enum_payload_match` | run, exit 9 | tag selects the arm; payload read |
| `enum_bad_arm` | compile error, exit 1 | an arm name not in the enum is refused |
| `arr_index_rw` | run, exit 15 | fixed array write then read |
| `err_arr_oob` | compile error or vfy rejection, exit 1 | constant index past N is refused |
| `pool_tree_sum` | run, exit 21 | a tree stored as a pool sums its leaves |

## 9. Memory safety

- Values live in regions, so vfy's existing bounds, typestate and region-size checks apply.
- Each misuse is a compile error or a vfy rejection, with a negative test.
- New vfy mutants are added for array out-of-bounds and tag-out-of-range; existing mutants do not change.

## 10. What is not verified

- Tagged union layout on aarch64, macOS and Windows (only x86_64 Linux is gated).
- Performance: no measurement exists yet.
- Phase 2 (records as values) is not designed in detail here.
