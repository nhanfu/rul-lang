# Rux progress log

Update per task: status, commit, gate result, blockers. Run everything with `sh selfhost/bootstrap.sh && sh selfhost/check_rux.sh`.

| Task | Status | Commit | Gate | Notes |
|---|---|---|---|---|
| T0 | done | see git log | answers cite `src/verifier.rs` lines (`rux-open-questions.md`) | `@bound` is verified by `vfy` for constant and `x & MASK` indexes only |
| T1 | done | see git log | `selfhost/tools/rux/inventory.sh` reproduces `rux-inventory.md` | 1129 files, 285k lines |
| T2 | done | see git log | `tests/rux/lines.ast` golden | lexer, parser, `--ast` |
| T3 | done | see git log | `lines.rux` gives the same `.rl` bytes as `lines.rul` | lowering for the C0 subset |
| T4 | done | see git log | `check_rux.sh`: 10 tests (lines + 9 feature tests with expected `.rul`, `.rl` and program output) | `--bless` writes goldens; review the diff |
| T5 | done | see git log | `bootstrap.sh`: rux is the fifth stage tool (asm vfy x64 hdr rux), stage 2 == stage 3; `rulc x.rux out` works | |
| T6 | done | see git log | `rulc x.rux out` reports a verifier error as `x.rux:LINE: ...`; `verr_recursion` test | uses `asm --lines` and the `# name:LINE` comments |
| T7 | done | see git log | 11 must-fail tests (`.err`), 7 of them with `--no-check` output that asm or vfy rejects | scope, cap vs builtins, loop bound, arity, 4 params, 64 locals, types, 255 proofs |
| T8 | done (level 0) | see git log | `check_rul2rux.sh`: files=1151 ok=904 fail=0 skipped=247 (asm rejects the original) converted_lines=4265 asm_lines=178867 | `cap`, `const` and leading `region_decl` proofs become Rux; the rest is one `asm { }` block |
| T9 | done (subset) | see git log | 31 rux tests pass (7 new: regmove, err_moved_use/join/loop/end/call/min; all must-fail ones also rejected by asm/vfy without the check) | typestate over `drop/move/new` only: use after move, if-join, loop back edge, call/return/end with a moved region; no leases yet. The rux check never runs on the `.rul` corpus, so the "no false positive on corpus" gate is covered only by the 31 Rux programs and the converted corpus (which is all `asm` blocks) |
| T10-T18 | not started | - | - | see final report |
