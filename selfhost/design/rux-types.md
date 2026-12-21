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

## 11. Decisions made while implementing phase 1 (not covered by sections 1 to 10)

Each entry says what the code does and why. Syntax first; the messages are in the `.err` files of section 8.

- U1. Union members. `enum NAME { m, m(i64, ..) }`: a member with a payload lists its payload types, and each
  must be `i64` (other types are refused: "a union payload must be i64"). A member without parentheses has arity 0.
  The tag of a member is its position in the enum, which is the value of the existing constant `NAME_m`, so plain
  enums and unions share one numbering. Reason: the verifier and `switch` already work on integer tags; a payload
  type other than i64 would need a second layout rule.
- U2. A union value is never a local, parameter, return value or field in phase 1. It exists only as an element of a
  union region. Store: `R[i] = NAME.m(e, ..)` (or `R[i] = NAME.m` for arity 0). Read: `switch R[i] { NAME.m(x, ..) => {..}
  NAME.m => {..} else => {..} }`. The payload names are read-only locals of their arm. Reason: values in regions are the
  only storage the verifier checks (typestate, bounds); a value local would need records as values (phase 2).
- U3. A union region is `region R: NAME slot S len N`. Element `i` occupies the words `i*W .. i*W+W-1` of the region,
  where `W = 1 + (the largest payload arity of NAME)`. The region is fixed: `min`/`max`, grow, new, free, move, drop,
  lease and `len(R)` are refused for it. Reason: the element count is what the program declares; growing a union
  region would change the stride of every element.
- U4. Tag out of range. A tag word that holds a value other than a member index goes to `else` (or to no arm when
  there is no `else`), because `BrTable` sends an index outside its table to its default. It never traps. Reason:
  the tag is read from memory, so the lowering must be total over i64. A vfy mutant checks that the table bounds
  are not weakened (section 9).
- A1. An array is `region R: [ty; N] slot S`, `ty` one of `i64 u8 f64 bool` (the region element types), `N` an integer
  literal, `N >= 1`. (A constant name is not accepted in phase 1: it would need const evaluation in the declaration.) It lowers to a region with `len N`. The type is fixed: no `min`/`max`, and
  grow, new, free, move, drop and lease are refused. `len(R)` is `N`.
- A2. No array values: no local arrays, array parameters, return values or fields in phase 1. An array is always a
  module-level region. Reason: a local array needs a region allocated per call, which is `RegionNew` and a lifetime
  rule the design does not cover.
- A3. Constant index. `R[k]` where `k` is an integer literal outside `0 .. N-1` is a compile error: "index 4 is past
  the end of the array `a` (length 4)". A runtime index keeps the existing bounds check (the load or store traps when
  the index is out of range, as for every region). Reason: the design asks for a refusal of a constant index; a
  runtime index is already safe.
- Scope of W1. The five red tests of section 8 are in `selfhost/tests/rux`. At W1 `check_rux` reports exactly those
  five failures. The two `.err` tests fail on the text (the compiler stops earlier, at the payload `(` or the array
  `[`), the three run tests fail at the same token. All other 214 tests pass.
- V-1. Constant index past the region size: decided, not implemented (blocked by the frozen corpus). Section 9
  asks for a vfy mutant for array out-of-bounds; this entry records why vfy does not refuse it yet.
  What the code does: vfy checks a RegionLoad / RegionStore index only through its RegionIndexInBounds proof
  (`ridx_proof`). With no proof (proof_idx 0) a constant index past the region is accepted, and the run-time check
  traps. The Rux compiler refuses the same access in an array (A3, `err_arr_oob`).
  The rule tried: refuse a constant index c with c < 0 or c >= max_len (`rd_max`, the region's declared maximum).
  max_len bounds the length at run time (min_len <= len <= max_len), so such an access traps on every run, and the
  rule is sound. It changes frozen verdicts. `selfhost/tests/wp-tier0/r05_bounds.rul` (RegionLoad index 2 on a
  region of length 2) and `selfhost/wasm/tests/w2_oob.rul` (RegionStore index 4 on length 4) are accepted in
  golden/vfy/corpus.txt. With the rule the corpus has 2 diffs and the mutants have 5 (r04_out_region.3,
  r05_bounds.1, r05_bounds.2, w2_oob.2, w4x_file.2), plus one changed error text (w2_oob.3, which now fails at node
  4 instead of the golden NonTopologicalEdge at node 7). The task keeps the 217 corpus and 684 mutant results.
  Why no narrower rule: a rux array `[i64; N]` and a Rul region of N with no RegionNew give the same image: a
  `region_decl` proof with lo = hi = N and no array flag (compare `selfhost/tests/rux/arr_bound_rw.rul` with
  `selfhost/wasm/tests/w2_oob.rul`). min_len does not separate them either, since min = max in both. The verifier
  therefore cannot tell a fixed array from the frozen region.
  Options, for the user to choose: (a) mark arrays in the image (a new proof witness or rule; a format change for
  asm, vfy and the Rust reference); (b) re-bless the two corpus accepts and the five mutant verdicts, so that every
  constant index past max_len is a verifier error (this changes frozen verdicts); (c) keep the current state: the
  compiler refuses a constant out-of-bounds array access, a run-time index is covered by its proof, and a constant
  index in a hand-written `.rul` traps at run time.
  Status: no code change for V-1. The red test and the mutant were not committed, because they fail the gate.

### Implementation notes (W2)

- `r_globals` grows from 1024 to 4096 words. The member payload table `UM_TAB` (3072, one word per member) is
  placed above the existing tables. Reason: the member index is global, so the table has to be indexed like `MEM_TAB`.
- `ENUM_TAB` slot 3 holds the element size `W` of the enum (1 + largest payload; 1 for a plain enum).
- A region's `R_FLAGS` bits: `RG_FIXED` (32) for an array, `RG_UNION` (64) for a union region; `R_OWNER` of a union
  region is its enum index + 1 (for the other regions the field keeps its earlier meaning).
- The region proof of a union region prints its bounds in words (`len N` gives `N*W`), as `put_bound` does.
- The `.err` of `err_arr_oob` was written with column 3 at W1; the index token `4` is at column 5 (`  a[4] = 1`),
  so the test expects `6:5`. The message is the one of section 8's table with the index and the array name filled in.
- A `switch` on a union (`switch R[i]`) checks its arms in W2 (`check_union_arms`: member of the union's enum,
  one name per payload value, a payload member is matched with its names) and then stops with the placeholder
  "a switch on a union is not lowered yet". W3 replaces that placeholder with the lowering.
- A union element read or written outside `switch` (`R[i]` in an expression, `R[i] = ...` before W3) is refused.

### Implementation notes (W3)

- A store `R[i] = NAME.m(e, ..)` lowers to: the element base `b = Mul i W` (`b = i` when W is 1); the tag
  `RegionStore i64x1 R b m`; then each payload value `RegionStore i64x1 R (b + k + 1) e_k`, with the values
  evaluated left to right. The index is evaluated first. Reason: the same order as an ordinary `r[i] = e`.
- A `switch R[i]` lowers to: the base `b`, the tag `$t = RegionLoad i64x1 R b`, then the existing `BrTable` lowering.
  The labels are members of the union through `G_SWUNI` (set for the duration of the table, then reset to -1).
  The tag comes from memory, so an out-of-range tag takes the default target, which is `else` (U4).
- The payload names of an arm are emitted as `$name = RegionLoad i64x1 R (b + k + 1)` at the start of the arm, as
  `let` does: they are read-only SSA values, scoped to the arm (`scope_save`/`scope_restore`). Reason: no new
  opcode, no slot, and a name read in another arm does not see them.
- A union value in an expression (`let x = NAME.m(..)`) is not accepted: it is refused by the call lowering, as
  before (the name is not a function).

### Implementation notes (W4)

- A fixed array lowers to a region with `len N` and the `RG_FIXED` flag: the same `RegionLoad`/`RegionStore` as
  any region, no new opcode. `len(R)` is the region's `RegionLen`, which is `N` for a fixed region.
- Two bound checks exist and they are different. (a) The compiler refuses a constant index past `N` (A3): this is
  the design's `err_arr_oob`. (b) vfy checks an index with a proof: `R[i] @bound(N)` needs `i` to be `x & MASK`
  with `MASK < N` (or a constant), and vfy rejects a wrong mask with `InvalidRefinementProof`. A load or store with
  no proof is checked at run time (the runtime trap of the region). Finding: vfy alone does not reject a constant
  index past `N` (`RegionStore i64x1 0 4 1` on a region of 4 is accepted; the runtime check traps). So the
  compile-time refusal is the only static check of a constant index; vfy's check applies to the `@bound` form.
- New tests: `arr_bound_rw` (run, exit 7), `verr_arr_index_unbounded` and `verr_arr_index_wide` (vfy rejects the
  unbounded index and the wide mask, the same messages as the scalar-region tests `verr_index_unbounded` and
  `verr_index_wide`). Goldens `.rul`/`.rl` of `arr_index_rw` and `arr_bound_rw` are blessed (new tests).
- Vfy mutants of the value types: `golden/vfy/mutants/rux/` (four images made from rux output, `arr_ok`,
  `arr_oob`, `tag_ok`, `tag_depth`), listed in `golden/vfy/mutants-rux.txt` and checked by `check_vfy.sh` as a
  separate line ("rux mutants"). The 684 frozen mutants and the 217 corpus entries are not changed. The verdicts of
  these four come from this verifier: there is no Rust reference for them. `arr_oob` changes the index mask from 15
  to 31 under `@bound(16)` (vfy rejects the proof); `tag_depth` changes a `BrTable` target depth from 3 to 9 (vfy
  rejects it as a control-flow error). Reason: the tag is read from memory, so the `BrTable` table must not depend
  on the tag value except through the default.

### Implementation notes (W5) and negative tests

- `pool_tree_sum` is an iterative post-order sum over a pool of `Node` values with an explicit stack in the fixed
  array `stack`. A recursive version needs `cap DIVERGE` (a cycle in the call graph), and the design's test
  does not ask for recursion; the stack version also exercises W4. The loop runs under `@bound(11)`: each of the
  eleven nodes is popped at most once.
- Goldens (`.rul`, `.rl`) are blessed for the new run tests `enum_payload_match`, `pool_tree_sum`,
  `arr_index_rw`, `arr_bound_rw`.
- Negative tests (each is a compile error; section 9 asks for one per misuse). Each `.err` is the stderr of `rux`:
  `err_union_arity` (a payload value count that does not match), `err_union_grow` (a region operation on a union),
  `err_union_read` (a union element in an expression), `err_union_payload_u8` (a payload that is not i64),
  `err_union_other_enum` (an arm that names a member of another enum), `err_union_arm_names` (a payload pattern
  with the wrong number of names), `err_arr_fixed_grow` (a region operation on a fixed array).
- Messages in `rux.rux`: `K_UN1` to `K_UN25`. Reason for the placement of the text: the token of the error is printed
  after the message, as for every other error of the compiler.
