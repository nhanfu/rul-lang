# Memory safety, complete and general: plan

Status: PLAN, not started. Written from measurements, not estimates. Base commit: 5c20db4 (rux-memsafe-proof).

## 0. The claim, stated exactly

Today's claim is narrower than "memory safe", and must stay so until the work below is done:

> For a program in the proof fragment, the kernel accepts a certificate that every array access is in bounds, and
> the runtime check is still present as a second layer.

The target claim, to be proved, is:

> For every Rux program P that the front end accepts, every region access executed by P is in bounds, and the
> emitted x86-64 code performs the same accesses as the source semantics (no access is added, removed or moved).

Two things must hold for the target claim: (a) the checker accepts every safe program (completeness, otherwise it is
useless), and (b) it accepts no unsafe program (soundness). Today (b) is tested, (a) is not: measured in run 29's
probe, 126 of 198 region programs are not checked at all, and at least 2 of the 5 non-fixture refusals are false alarms.

## 1. Measured baseline (commit 5c20db4)

Measured with rux --oblig and the kernel, all 198 files that declare a region (scratch script, not committed):

| Outcome | Files | Meaning |
|---|---|---|
| Kernel accepts | 43 | 38 are proof fixtures, 5 are bench programs |
| Kernel refuses | 29 | 24 are intentional `bad_` fixtures, 5 are other |
| Outside the fragment | 126 | not checked at all (64%) |

Reasons for "outside the fragment" (first error line of the generator):
- 50: region needs a fixed length (min equal to max) for the proof slice
- 13: call with more than 4 arguments
- 12: statement not supported by the proof slice
- 8: index uses a region that is not declared
- the rest: moves, leases, capabilities, io_async (these are ownership rules, not bounds)

Bench programs (tools/bench/rul50): 40 files, 5 accepted, 1 refused, 34 outside the fragment.

Known false alarms among the 5 non-fixture refusals:
- index_mask.rux: `ring[i & 15]` on 16 cells is safe, refused, because `&` is not modelled.
- arr_index_rw.rux: `a[i]` in `while i < 16` with no invariant; safe, refused, because `i >= 0` is not inferred across iterations.
- RUL50-32.rux, arith.rux, effects.rux: not yet examined.

Known soundness-relevant gaps (not false alarms):
- V-1 (vfy accepted a constant index past the region size): done, vfy now refuses it (D-P75, rux-proof.md section 46, commit 31347f5).
- Trust in the generator's meaning of `mono`, `cell`, `store` lines (D-P26, D-P46). The kernel checks their use only.

## 2. What "complete and general" needs

Five layers. Each has a gate, and a layer is not started until the one below it passes.

### L0. Formal semantics (prerequisite, nothing else can be claimed without it)

- A small-step semantics for the Rux source subset that the proof covers: integers as i64 with wrap-around, regions as
  fixed-size arrays, loops, calls, contracts.
- A small-step semantics for Rul (SSA text), derived from doc/rul_spec_v1.md and checked against the golden corpus.
  Golden files are regression only (user rule: never change a golden to pass a gate).
- Gate: the semantics runs the 1069-case corpus and matches the existing outputs. Mismatch is a spec bug to fix in the
  spec, not in the golden.
- Where it lives: a Lean 4 file in the existing lean-proof project (decision in D-P25: Lean is a checker of the
  semantics, not a trusted kernel for Rux).

### L1. Soundness of the checker against L0

- Prove, in Lean, that every obligation rule (R1 to R15) is sound with respect to L0: if the kernel accepts the
  certificate, the bound holds in every execution.
- This is the only place Lean proves a claim about Rux. The kernel (oblig.rux) stays the trusted runtime checker;
  Lean checks that its rules are right.
- Gate: one Lean theorem per rule. R13 (square of a linear form) first, since it is the smallest.

### L2. Completeness of the fragment (where the 64% comes from)

Each item is a separate change with its own test and a measured before/after count on the 198 files.

1. Region length as a value, not a literal (removes most of the 50 "fixed length" refusals). Gate: a region of
   length n (variable, with a requires) is checked; the count of "fixed length" refusals drops.
2. Bitmask index `i & (2^k - 1)` and shifts by constants. Gate: index_mask.rux accepted.
3. Invariant inference for simple counters: `i` starts at a constant and only increases by a constant under a loop
   test `i < c`, so `0 <= i` holds. Gate: arr_index_rw.rux accepted without a hand-written invariant.
4. Calls with more than 4 arguments (the generator's call frame). Gate: a 5-argument call with a requires is checked.
5. Statements in the 12-case list, one at a time, each with a fixture.

Every item that adds a kernel rule is charged to the rule budget (D-P17: at most 300 lines per rule) and to the kernel
cap, which is 4000 lines today. If the cap is reached, the next item needs a decision on the cap, not a silent change.

### L3. Compiler correctness for bounds (vfy and x64)

- vfy's RegionIndexInBounds check must be shown to imply the L0 bound. Fix V-1 in vfy (refuse a constant index past the
  size). This changes vfy's behaviour, so the frozen corpus (217 same, 684 mutants) must stay green; V-1 is recorded as a
  decision because the Rul corpus is frozen.
- x64 must emit the same accesses as the Rul it reads. Method: differential testing on the 1069 corpus and on random
  programs (generated from the L0 grammar) comparing L0 traces with x64 traces. Zig is allowed for the test driver (user
  rule: tests in Zig), not as proof.
- Gate: zero trace differences on the corpus, and at least 10^5 random programs.

### L4. Runtime backstop (kept forever)

- The runtime bounds check stays in the emitted code. Proofs remove it only as an optimisation, and only after L1 and L3
  both pass. Until then, a bad index is a trap, not undefined behaviour.

### L5. Trusted base, stated as a list

- Kernel oblig.rux (trusted for its checks), generator rux.rux (not trusted: its output is checked), vfy, x64, the
  semantics of L0, the Lean proof checker. Each item gets a line in the design doc saying what it is trusted for.
- Gödel limit: a compiler written in Rux cannot prove itself correct inside Rux. L1 and L3 therefore use an external
  checker (Lean) for the metatheory, and Rux only for the per-program certificates.

## 3. What is not promised

- Full proof of the Rux compiler in Rux: not possible in the way the question asks. The external-checker route in L1 and
  L3 is the honest form.
- Real numbers (ℝ): not in scope. Rux has i64 and bounded integers. See the earlier answer on ℚ.
- Existentials and the two-word tableau: deferred (D-P30, D-P31), unchanged.

## 4. Decisions needed from the lead before L0

1. Target: (a) per-program certificates only (current), or (b) a compiler-level theorem in Lean (L1 + L3). Recommended: (b),
   since (a) cannot say anything about programs outside the fragment.
2. Lean as checker of the semantics (not trusted kernel): recommended, as in D-P25.
3. V-1 change to vfy: needs approval, because it changes a frozen behaviour.
4. Budget: L0 + L1 is a separate project, estimated in weeks, not in runs. Confirm before starting.

## 5. Order and gates (summary)

| Step | Needs | Gate |
|---|---|---|
| L0 semantics for Rux subset | decision 2 | runs 1069 corpus, matches outputs |
| L1 Lean soundness, R13 first | L0 | theorem for R13 |
| L2.1 region length as value | none | fixed-length refusals drop |
| L2.2 bitmask | none | index_mask accepted |
| L2.3 invariant inference | none | arr_index_rw accepted |
| L2.4 calls over 4 args | none | fixture accepted |
| L3 V-1 and differential tests | decision 3 | zero trace differences |
| L4 keep runtime check | L1 and L3 | always on |

L2 can start now and is independent of L0 and L1; it improves completeness only, not soundness. L0 and L1 are what make
the claim general.

## 6. Lead decisions and status (run 28)

Decisions: (a) target is the compiler-level theorem in Lean (b); (b) Lean checks the semantics, it is not a trusted
kernel (D-P25); (c) V-1 in vfy: done later, by decision of the lead (D-P75, commit 31347f5);
(d) this run does L2 items 1 to 4 and the L0 design document, no Lean code.

Status at run 28: L2.1 to L2.4 done (`rux-proof.md` section 36, with counts). L0 design: `rux-semantics-l0.md`. L1, L3 not
started.

Status on 2026-12-28: L0 is in Lean for a subset of Rux (`tools/lean/RulSem.lean`), and L1 has soundness theorems for the rules of the
kernel (`tools/lean/RulSem`); section 7 gives the scope and the exceptions. L3 is not started and not claimed.

Later run: H1 done (D-P65, `rux-proof.md` section 37). H3 done (D-P66 and D-P68, sections 38
and 40; a `kernel fn` with a length parameter cannot be proved). H2 (V-1) is now done (D-P75, commit 31347f5).

## 7. Completion under the agreed scope (D-P74 and later)

Agreed by the lead: the plan is complete for the scope below. The three items left out are recorded as exceptions, not as open work.

Done:
- Kernel soundness fixes K-1, K-2, K-3 (commit 31a5f22) and K-4 (commit abadc67, D-P74). `check_proof.sh`: 306 pass, 0 fail.
- Lean proofs in lean-proof of soundness for the rules the kernel has: R1 to R5, R9, R11 to R15, R3 in pair form and R11 when app atoms hold VAR (commits 7066f91, fab72c2, 222e24d, 60ae7ef, ef68c1d). Build green, no sorry, standard axioms only.

Exceptions (not done, by decision):
- E1. Rules R6, R7, R8, R10 are not in the kernel. R6 (read after write on regions) is covered by R14 and R15. R7 and R8 are not needed by any program in scope. R10 (substitution under a monomial) was added later as D-P76 (`rux-proof.md` section 48): R2 and R12 take the substitution `A := L`, with a Lean proof (`r10_sound`, `r10_r2_sound`).
- E2. The check against the Lean semantics covers 83 of the 1069 corpus cases (all 83 match, 0 mismatch). The other 986 are outside the modelled subset (real numbers, external calls, dynamic arrays, cases without a runnable binary). The claim is "matches on the 83 comparable cases", not "matches the corpus".
- E3. The build tools (rulc, vfy, the x64 back end) have no Lean proof. They are in the trusted base (section 2, L5). Their evidence is the differential tests (check_vfy, check_x64) and the fixed-point check (check_x64). This is stated as trust, not as proof.

- E4. The kernel `oblig.rux` is trusted for its checks. It is not proved in Lean line by line. Lean proves that
  its rules are sound against L0 (section E1 and the L1 table). A bug in the kernel's code, not in a rule, is not caught
  by Lean. It is guarded by the mutants and the tests of `check_proof.sh` (K-1 to K-4 were found this way).

- E5. The facts of operators (`rux-proof.md` section 49, D-P78 to D-P83) are hyps the generator writes. Each schema is a Lean theorem over the L0 operators
  (`RulSem/OpFacts.lean`) and its premises are obligations the kernel checks. That the generator writes the right premises is guarded by mutants and by a
  random test, not by a proof.

What the scope claims: every program the kernel accepts has obligations proved by a rule that Lean has shown sound, given the trusted base in E3. Section 0 and section 3 are unchanged; the compiler-level theorem (L3) is not claimed.

## 8. Attack run on the default build path (rux, asm, vfy, x64)

Found: move then re-declare was not memory safe. `move(a, b)` gives `b` the buffer of `a`, but `new`, `grow` and a
region receive on `b` checked the declared maximum of `b`, not the size of the buffer it now held. Programs wrote
past the buffer (a segmentation fault, or silent damage to another region).

Fixed: the capacity travels with the buffer in the runtime descriptor, and `new`, `grow` and a region receive check
it as well as the declared maximum; past it they trap with exit 74. Tests: `tests/attack/trap_rgnmove_*` and
`ok_rgnmove_10_recapacity`.

Not covered by this fix (found by reading, no test): in a `--shared` export, a buffer parameter binds the caller's
pointer and length but keeps the declared maximum as capacity, so `new` or `grow` on it can pass the caller's buffer.
A region moved out of a buffer parameter also keeps the caller's pointer across calls. Both points are closed by the
decision on `buf_mut` below: a `--shared` export takes no writable caller buffer.

Found: an index into a union region was multiplied by the element size before the bounds check, so a large index
wrapped back into the region and read or wrote another element. Fixed in `rux`: an index not below the element count
becomes -1 before the multiplication and traps with exit 71. Tests: `tests/attack/trap_idxunion_*`. The Rul text of
`tests/rux/enum_payload_match` and `pool_tree_sum` changed with it.

Found: a task run inline (`io_blocking`, `io_evented`) read, wrote and freed the caller's regions. Fixed for calls
without a coroutine handle (`rux-io.md`, last section); tests `tests/attack/*thrinline*`. An inline worker that
receives a coroutine handle shares only the regions named in its `effects(...)` clause; tests
`tests/attack_div/*coroeff*`, mutant `golden/vfy/mutants/rux/coro_handle_undeclared.rl`.

Exception (closed): an `extern` call could be given a length larger than the buffer (`memset(mut(b, 0, 16), 65, 10000000)`
crashed). The syntax decision is `bytes(k)` on an extern parameter: that argument is a byte count which must lie in
0..L, where L is the length of the buffer passed as argument k (0-based, which must be a `ro` or `mut` buffer). The
compiler lowers the check to two `FfiBuf` descriptors of length 0 (offsets `L - count - 1` and `count - 1`, in the
mode of the buffer), so the existing slice check traps with 71 exactly when the count is negative or above L. A
constant count above L is refused by `vfy` (`FfiCall byte count bytes(k) ...`). `vfy` does not verify the runtime
check for a non-constant count; that rests on the lowering in `rux.rux`. Foreign functions are otherwise in the
trusted base. Tests: `tests/attack/ok_extern_bytes_*`, `tests/attack/trap_extern_bytes_*`,
`tests/attack_div/refuse_ffitrust_01_memsetlen`; mutant `golden/vfy/mutants/rux/ffi_bytes_over.rl`.

Attack run results that are not memory bugs: an unbounded spawn loop runs under `DIVERGE`; `join` of a forged or
already joined handle returns -3 (checked in `rt/sys.S`). A `requires` check needs no
capability (`FailExit`), so a `cap NONE` program with a `requires` is accepted.

Fixed or decided:
- `ok_02_param_req`, a `cap NONE` program with a `requires`, was refused by `vfy` because the check ended in
  `SysExit 63`, which needs `STDIO`. A failed contract now ends in `FailExit` (0x93, exit 63, no capability; D-M46,
  commit bc1f331), and `vfy` accepts the program.
- a region receive takes the channel maximum. `move(a, b)` swaps the buffers, so `b` can hold a buffer smaller than its declared maximum; `drop(b)` keeps that buffer. `cg::g_chan` (`x64.rux`) now compares the capacity of the destination with the channel maximum before the receive and, when it is smaller, maps a fresh zeroed buffer of the channel maximum and sets base and capacity. `vfy` already refuses a destination whose declared maximum is below the channel maximum (`golden/vfy/mutants/rux/recv_small_dest.rl`, `tests/attack/refuse_recv_small_dest`), so the new buffer never exceeds the declared maximum. Tests: `ok_recv_option1`, `ok_rgnmove_07_recv`, `ok_rgnmove_09_recv` (value 3).
- buffer release at a receive. The runtime word `RT_OWN` (r15 + 2448, one bit per region slot) says that this
  thread's own code mapped the slot's buffer: `rt_task_spawn` for the start buffers of a task, `cg::iso_enter` for those
  of an inline call, `cg::g_chan` for a receive. `cg::g_chan` unmaps such a buffer when a receive replaces it;
  `cg::g_rmove` exchanges the two bits with the two buffers and unmaps nothing, so a buffer always has exactly one
  descriptor and a buffer that a move gave to another region stays mapped until that region replaces it or the task
  ends. `rt_task_release` (at the join) and `cg::iso_leave` unmap the buffers that are left. `cg::iso_leave` restores the
  caller's word; `cg::sh_bind` clears the bit of a slot that gets a caller's buffer. The start-up buffers of the main
  thread and the `--shared` buffers never have the bit; capacities only grow, so each start-up buffer is replaced at most
  once. Tests in `tests/attack_div`: `bounded_loop_move_recv`, `bounded_task_two_recv`, `bounded_inline_two_recv` (growth
  0), `ok_moverecv_01_lastround`, `ok_moverecv_02_startbuffer` (values).
- STDIO and `SysExit`: `SysExit` keeps `CAP_STDIO` for the exit codes of the user (lead's decision, after the cost
  measurement: 8 `vfy` mutants change, 4 stop rejecting). `ok_02_param_req` passes since `FailExit`.
- a `--shared` library that used a channel, a task or a file descriptor crashed at the call. `cg::sh_init` did not
  set the channel block, the descriptor table and the capability word, and the runtime routines were not in the library,
  so `cg::rtcall` jumped into its ELF header. `cg::rt_init` and `cg::rt_routines` (`x64.rux`) now serve executables and
  libraries. A trap goes through `cg::sh_trap`: in a task of the library it ends the process with the trap code, because
  the frame of the export belongs to another thread. Tests: `tests/shared` (`run.sh`).
- a buffer parameter of a `--shared` export could be grown past the caller's buffer. `cg::sh_bind` set the base and
  the length of the slot but left the capacity at the declared maximum; the capacity is now the caller's element count,
  so `new` and `grow` past it trap with 74, the status of the export. Test: `tests/shared/param_grow` (removed by the `buf_mut` decision below).
- after a `--shared` export returned, the library kept the address of the caller's buffer, and a later export that used
  the slot as its own region wrote into it, also after the caller had freed it. `cg::sh_bind` now keeps the library's own
  buffer of the slot (`cg::sh_save`, `RT_UNB` in the runtime block) and `rt_unbind` (`rt/sys.S`) gives it back when the
  export returns (`cg::sh_wrap`) and when it traps (`cg::sh_trap`), to the slot that holds the caller's buffer at that
  moment. When a receive replaced the caller's buffer, the replacement is unmapped. The later export then runs on its own
  buffer. Tests: `tests/attack/ok_sharedstale_01` to `05` (libraries with a host program, see `run.sh` there; 03 and 05 were removed and 01, 02, 04 rewritten without `buf_mut` by the decision below).
- host threads calling a `--shared` library at once crashed (exit 139 with 2 or 8 threads): the runtime block, the Rul
  stack, the saved frame for traps (library words `SH_RT`, `SH_STK`, `SH_LAND`), `RT_DEPTH`, `RT_UNITS` and the
  `RT_UNB` record of `cg::sh_bind` were one copy for the process. Decision of the lead (option 2, per-thread state):
  threads share only the code, the constants and the list of blocks; every word a call writes is the calling thread's
  own. `cg::sh_init` makes a runtime block and a Rul stack (`MAP_NORESERVE`) on the thread's first call and keeps the
  block in a TLS word (`PT_TLS`, relocation `R_X86_64_TPOFF64`, `DF_STATIC_TLS`); `cg::sh_wrap` reads it on each call,
  and `cg::sh_bind` and `rt_unbind` write only into it (`RT_SHLAND`, `RT_SHSTK`). One-time lock: the list of blocks is
  changed under a lock in the library image that a thread takes once, when it links its first block
  (`rt_sh_reclaim`, `rt_sh_link` in `rt/sys.S`), never during a call and never while code that can trap runs. The
  block of a thread that has ended is unmapped by the next first call of any thread (`rt_sh_free`: descriptors from 3
  up, region buffers, channel block, Rul stack, block). Tests: `tests/attack/ok_shared_threads_2`,
  `ok_shared_threads_8` (1, 2 and 8 threads, exit 0), `ok_shared_threads_reclaim` (1600 short-lived threads, mapping
  count bounded).
  Still open: a block is unmapped at the next first call of another thread, not when its thread ends (the library has
  no hook at thread exit); a block that spawned tasks (its task table is set) or that belongs to the parent of a `fork`
  is kept, not unmapped; a task handle is valid only in the host thread whose call spawned it.
- BUG (closed by the rule below): two host threads that passed the same writable buffer (`buf_mut`) to one export at
  once were not refused: `rux`, `asm`, `vfy` and `x64` accepted the library, and the host ran with exit 0 (the two calls
  wrote the same cells). Case: `tests/attack/refuse_shared_same_buffer`, now REFUSED at compiler.
- Decision (lead, final): a `c_export` function in a `--shared` library must not take a `buf_mut` parameter. It is
  refused at build time: by `rux` at the `c_export` attribute (`rx::refuse_bufmut` in `rux/rux.rux`, every build,
  since `rux` does not know the build mode), and by `vfy --shared` in the export record (`vf::e_bufmut` in
  `rux/vfy.rux`, `rlfx_rec`, for a `.rul` input). The message names the symbol and the parameter. `buf_ro` stays
  allowed. Callers get results by the library writing into its own region and the host reading it through a separate
  call (a getter or a read-only export), so no writable caller memory crosses a call. Consequences: the same-buffer bug
  is closed by the rule; the overlap-table design (a runtime table of caller buffers that two host threads may not
  share) is not needed; the stale-pointer fix (`cg::sh_bind`, `rt_unbind`, `ok_sharedstale_*`) stays, because a `buf_ro`
  caller buffer is still bound and released per call. Regions of a `--shared` library are per host thread (see above),
  so a getter reads the value that the same thread wrote. Test cases rewritten without `buf_mut`: `ok_shared_threads_2`,
  `ok_shared_threads_8`, `ok_shared_threads_reclaim`, `ok_sharedstale_01_return`, `ok_sharedstale_02_trap`,
  `ok_sharedstale_04_two`; deleted: `ok_sharedstale_03_moved` (a move of a leased buffer is refused: "region b is written
  while it is leased") and `ok_sharedstale_05_replaced` (a receive into a leased region is refused: "a region is in the wrong owned or leased state"), and
  `tests/shared/param_grow` (its capacity check is for a writable caller buffer, which no longer exists).

- Decision (project owner, 2026-12-29): the rule above is relaxed, for callers in C. A `--shared` export takes
  `buf_mut` again, and runs on a private copy: `x6/dyn` (`sh_copy_in`) copies the caller's buffer to the calling
  thread's Rul stack and binds the region to the copy; `sh_copy_out` copies it back only when the function returns, so a
  trap leaves the caller's buffer as it was. The body never holds writable memory of the caller. Limits: at most 8 MiB
  per `buf_mut` (status -3); `vfy --shared` refuses the export when the program drops, moves, sends or receives the
  region, or starts a task, because the copy must stay mapped. Not covered, as with any C function: a caller that states
  a length above the real one, and two threads that give one output buffer (the buffer holds what one of them left).
  Tests: `tests/shared/buf_mut`, `tests/attack/ok_shared_same_buffer`.

Fixed: `cap auto` now sees a call through a function table. `rx::ft_edges` (called from the `call ops[i](...)`
lowering) adds a call edge from the current function to every member of the table, so a cycle through a table
needs `DIVERGE`; a member that is the current function needs it at once. The union of the capabilities of the
members was already granted, since `cap auto` collects the needs of every function of the program. Test:
`tests/attack/ok_recmutual_03_autocap` (value 3; it was refused by `vfy`, `MissingCapability { required: 8 }`).
