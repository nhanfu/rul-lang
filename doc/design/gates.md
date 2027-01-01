# Gate list

Moved out of `doc/design/master-plan.md` (its section 3) on 2026-12-28, without change of text. The counts are from the dates written below; run the gates again before relying on them. Index: `master-plan.md`.

## 3. Gate list (for every phase in this document)

bootstrap stage 2 equal to stage 3 (asm 391171, vfy 520294, x64 335729 bytes); check_rux 691; check_proof 439; check_cost 11; check_modules 54; check_employee 20; check_employee_rules 59 (run with bash); check_summary 1052 same, 17 refused, 0 different, 140 unsupported; check_jumps 93; check_join 4; check_sort 13; math check_math 3, drift 17; check_crosskernel 5; check_oblig_format 21; check_package 11; check_editor 9; check_lines (no file over its limit, twelve exceptions); check_lean 3 with 31 theorems and only the axioms Classical.choice, Quot.sound, propext.

These are the counts on develop at 195f9487 (the new paths); they were all run on that commit.

### 3.1 Run on branch `claude/master-plan-issues` (2026-12-27)

Same counts as above for: bootstrap (same sizes, stage 2 equal to stage 3), check_rux 691, check_proof 439, check_cost 11, check_modules 54, check_employee 20, check_employee_rules 59, check_summary (1052, 17, 0, 140), check_jumps 93, check_join 4, check_sort 13, math drift 17, check_crosskernel 5, check_oblig_format 21. check_package 11 parts (use_unknown has 8 cases, manifest 18). check_editor: words 9, tokens 4, scopes 9, vscode 10, diagnostics 29.
Not run there, for want of a tool in that environment, and not touched by the branch (no change in `tools/lean/`, `rux/proof/` or the kernel): check_lean, the Lean part of check_math, check_arena and check_arena_grow (both need `lake`), the `extension` part of check_editor (needs the VS Code binary).
Second table: check_rux_comments ok; check_vfy 27 same; check_x64 291 same; check_cli 115 same, 15 unsupported; check_m7 pass; tests/shared/run.sh pass; check_asm 0/0 (the same on develop); check_aarch64 PENDING-CI on x86_64; check_wasm 50 same; check_tier0 pass; check_tier2 45 same; check_opt 225 same with 2 rejected by the verifier, `r05_bounds` and `w2_oob` (the same on develop db7227f5); check_tools decompile 220 same; check_rulc_src 20; check_depth 27; check_oblig_cache 12.

New gate since then: check_lines (U6), with its rule tests `rux/tests/lines/run.sh` (7).

Run again after `rux/softf64.rux` (module-state.md, section 7): the same counts, except check_rux 692 (the module's test `mod_softf64`) and the two summary lines of tier2 in `rux/golden/check/summary.txt` (7578 nodes, from 7515). check_tier0 30, check_tier0_f64 20, check_tier2 45, check_cli 115 and check_bench 83 give the same results with the module.

Gates for the files of section 2.2. They are needed for every phase of the split, and for any other change to these files:

| Gate | Covers | Last known result |
|---|---|---|
| check_modules | `use` and modules | 54, `errors2.out` and `tooling.out` |
| check_rux_comments | the comment lines of the ported sources | passed, `errors2.out` and `tooling.out` |
| check_vfy | vfy.rux | C.3 |
| check_x64 | x64.rux | C.3 |
| check_traps | the line `trap NN: ...` in the runtime, a library, the Windows and the AArch64 images; needs cc, as, python3 | 32 |
| tests/crash/run.sh (run with bash) | the crash corpus through `ruxc`, and the table of trap codes in `crash-proof-plan.md` (P4) against `x6/base.rux` and the corpus | 78 |
| check_slots (also run by check_x64) | no two globals `G_*` of a program share a slot; two mutants | 13 |
| check_cli | cli.rux | C.3 |
| check_m7 | shared libraries | C.3 |
| tests/shared/run.sh | shared libraries | C.3 |
| check_asm | asm.rux | no count found |
| check_aarch64 | aarch64.rux | no count found |
| wasm/check_wasm | wasm.rux | C.3 |
| tier0/check_tier0 | tier0.rux | C.3 |
| tier2/check_tier2 | tier2.rux | no count found |
| opt/check_opt | opt.rux | no count found |
| `tools/check_tools.sh` | decompile.rux, its only tool since the others were removed; the argument `decompile` is optional since 2026-12-28 | 220 same plain, 220 same compact |
| check_ruxc_src | the compiler sources through ruxc, link.rux and decompile.rux too | C.3 |
| check_depth, and the `.link` tests of check_rux | link.rux, by `rul link` on a few programs. No gate made only for link.rux was found; phase 6 needs one | no count found for check_depth |
| check_arena, check_arena_grow | the arena | C.3 |
| check_oblig_cache | the cache of proof results | C.3 |

C.3 is the table "Counts that must not change" in `crosskernel-and-cost.md`. Its numbers are from an earlier head, and these gates were not run for this document. Before phase 0, run every gate of this table once on the head of that day, and write the counts here.

### 3.2 Run on branch `claude/master-plan-next` (2027-01-01)

`sh rux/check_all.sh --all` on Linux x86_64. Not passing for want of a tool in that environment: `check_arena`, `check_arena_grow` and the Lean part of `check_math` (`lake`), the `extension` part of `check_editor` (the VS Code binary). `check_prof` runs nothing and says PENDING where `perf` is not installed. Nothing was run on Windows, macOS or AArch64.
