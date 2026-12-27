# Master plan: what is open, in one place

This document is the index for the open work. Each line points to the document that holds the detail. Status words: DONE (merged on the branch
and checked by its gate), RUNNING (an agent is working on it, in its own worktree), PLANNED (a document exists, no code), NOT STARTED (no document yet).
Nothing here is pushed to a remote unless the user says so.

## 1. Index of open work

| Area | Document | Status | Next step |
|---|---|---|---|
| Cost coverage (cases that are missing or weak) | cost-coverage.md, sections 1 to 10 | DONE on the branch (plan run 50fa3d5b, execution 05a5a994) | none |
| Cost minimum, lower bounds, sorting table | cost-coverage.md, section "Lower bounds and sorting"; cost-clauses.md | DONE on branch cost-min (14 commits, gate check_cost 11); NOT MERGED | merge into rux-primitives after the gates pass; watch the conflicts in rux.rux and check.py |
| Sorting examples | examples/sort/, selfhost/check_sort.sh | DONE (1b7caef9, 0b3b4efb) | none |
| Join example | examples/join/nested.rux, selfhost/check_join.sh | DONE (9007be98) | none |
| Error handling (SysResult) | error-handling.md | DONE on branch error-result (commits a500ae2e, 37b54b24, f806ae50, 3b55f759, and the four before); NOT MERGED; the gate run had no final report yet | confirm the gates on 3b55f759, then merge |
| Editor support (highlight and language server) | tooling-plan.md | DONE on branch tooling-impl (phases 1 and 2, 12 commits, gate check_editor); NOT MERGED. Known gap: a `cost_min` word in the merged language needs the words list updated | merge after the gates; then decide the licence (below) |
| Cross-checker in Python and Lean | crosskernel-and-cost.md, crosskernel-lean.md | DONE for phases P0 to P5 | none |
| Math library (min, max, ilog2, pow2) | math-library.md | DONE (098ce04b, 58201ca6), with three open compiler gaps | see math-library.md |
| Long files: split into modules | section 2 of this document | NOT STARTED (decided to plan only) | plan, then user decides the order |
| Kernel proof gaps (`!=` on integers in contracts) | rux-proof.md | NOT STARTED; found in cost-coverage | a small red test first |
| Package manifest and sandbox (package.toml; program manifest name open until the phase 1 report) | package-config.md; example in selfhost/design/examples/rux-package.example.toml | DRAFT approved as a direction; phase 1 (package folder compiled with the program, caps checked) RUNNING on branch package-phase1, worktree package1 (20 commits so far) | when the report is in: check the gate, merge; phase 2 (artifact) and phase 3 (process isolation) NOT STARTED; user to decide: convert packages/* (now: no); level 2 (paths) not planned yet |
| Cost of data-dependent exits (T6): lower bounds for loops with break, return or a second condition, cost by a data quantity such as inversions, and the tight case by a named input | cost-coverage.md, section "Lower bounds and sorting", item T6 | NOT STARTED; separate plan, after the fixed-loop phase of cost_min is merged | write the plan for T6 as its own document, then decide the order with the user |
| Licence and publishing of the editor extension | tooling-plan.md, section 8 | DECISION FOR THE USER | none until decided |

## 1.1 Data-dependent cost (T6, not started)

Not covered by the fixed-loop phase of `cost_min`. Covers:
- loops with `break`, `return` or a second condition: each exit needs its own obligation (the counter is at least E at that exit);
- lower bounds that depend on the data (for example insertion sort on sorted input, binary search at its best);
- cost by a data quantity (for example the number of inversions k), with a ghost variable in the loop body;
- the tight worst case, with a named input and its counted steps.

Not covered by T6: recursion with two calls (refused today), and the lower bound of a class of algorithms (a separate Lean development).
Cases that wait for T6: insertion with early stop, binary search, heap sort (sift-down), and the data-dependent part of the sorting table.
Next step: a plan document of its own, written by an agent, after the fixed-loop phase is merged.

## 2. Long files (not started)

Measured on branch rux-primitives at commit 256165fa, lines of the tracked source files, without `lean/` and without Markdown:

| Lines | File | Note |
|---|---|---|
| 34,912 | selfhost/rux.rux | compiler |
| 15,051 | selfhost/cli.rux | command-line interface |
| 11,509 | selfhost/vfy.rux | verifier |
| 8,475 | selfhost/asm.rux | assembler |
| 7,996 | selfhost/x64.rux | x86-64 backend |
| 4,896 | selfhost/tools/decompile/decompile.rux | tool |
| 4,410 | selfhost/tools/link/link.rux | tool |
| 4,176 | selfhost/tier0/tier0.rux | tier 0 backend |
| 3,994 | selfhost/opt/opt.rux | optimiser |
| 3,950 | selfhost/proof/oblig.rux | proof kernel, cap 4000 |
| 3,496 | selfhost/tier2/tier2.rux | tier 2 backend |
| 3,095 | selfhost/wasm/wasm.rux | WebAssembly backend |
| 2,969 | selfhost/aarch64.rux | ARM backend |
| 2,128 | selfhost/rt/sys.S | runtime, assembly |
| 1,590 | packages/http/http.rux | package |

Limit decided by the user: 2000 lines per `.rux` file. `.rul` files of `rul-lang` keep their own limit of 5000. Files over 2000 lines: rux.rux, cli.rux, vfy.rux, asm.rux, x64.rux, decompile.rux, link.rux, tier0.rux, opt.rux, tier2.rux, wasm.rux, aarch64.rux. `oblig.rux` (3950) follows its own cap of 4000. `packages/http/http.rux` (1590) and `selfhost/rt/sys.S` (assembly, 2128) are within or outside the rule as shown: `sys.S` is not a `.rux` file.
The proof kernel has its own cap of 4000 lines and must not grow beyond it.

### 2.1 What the split must keep

- Every expected output stays byte for byte: the bootstrap check (stage 2 equal to stage 3), the golden outputs, and every gate count in section 3.
- The obligations and the trust table of the proof kernel must not change when a file is split (a split changes the layout of the sources, not the rules).
- The module system (rux-modules.md) already gives one qualifier per file, so a split by `use` is possible. Whether the compiler can compile itself across several `use` files is NOT verified; it is the first question of the plan.

### 2.2 Phases (to be run later, one file per phase)

0. Check first: can the compiler bootstrap from several files joined by `use`? Red test: a two-file split of one small compiler module, bootstrap equal. Stop if it cannot.
1. Split the files over 2000 lines in order of size, smallest first (decided by the user):
   1. `selfhost/aarch64.rux` (2969)
   2. `selfhost/wasm/wasm.rux` (3095)
   3. `selfhost/tier2/tier2.rux` (3496)
   4. `selfhost/opt/opt.rux` (3994)
   5. `selfhost/tier0/tier0.rux` (4176)
   6. `selfhost/tools/link/link.rux` (4410)
   7. `selfhost/tools/decompile/decompile.rux` (4896)
   8. `selfhost/x64.rux` (7996)
   9. `selfhost/asm.rux` (8475)
   10. `selfhost/vfy.rux` (11509)
   11. `selfhost/cli.rux` (15051)
   12. `selfhost/rux.rux` (34912), last: the bootstrap depends on it most.

Each phase: a red test (a check that fails while the file is over 2000 lines), the split, the full gate list, one commit per phase. A phase that changes a golden output stops and reports it.
`selfhost/rt/sys.S` is assembly, not a `.rux` file, and is not part of this order. `packages/http/http.rux` (1590) is already within the limit.

### 2.3 Decisions for the user

1. Limit for `.rux`: DECIDED, 2000 lines.
2. Order: DECIDED by the user, from smallest to largest, as listed in 2.2.
3. Should the limit be enforced by a gate once the split is done? Recommendation: yes, with the list of exceptions written down. Still open.

## 3. Gate list (for every phase in this document)

bootstrap stage 2 equal to stage 3; attack 643; attack_div 146 with only the four known lines; check_proof 433; check_oblig_format 21; check_rux 624; check_employee 20; check_employee_rules 59; check_cost 10; check_jumps 93; check_summary 17 refused; check_crosskernel 5; check_join 4; check_sort 13; selfhost/math/check_math.sh 3 and drift 17; selfhost/crosskernel/check_lean.sh 3.

## 4. What this document does not cover

Items in the other documents are not repeated here; this file only points to them. Where a status here and a status in another document differ, the other document is right and this one must be corrected.
