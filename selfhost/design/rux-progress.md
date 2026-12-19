# Rux progress log

Update per task: status, commit, gate result, blockers. Run everything with `sh selfhost/bootstrap.sh && sh selfhost/check_rux.sh`.

| Task | Status | Commit | Gate | Notes |
|---|---|---|---|---|
| T0 | done | cbb1b06 | answers cite `src/verifier.rs` lines (`rux-open-questions.md`) | `@bound` is verified by `vfy` for constant and `x & MASK` indexes only |
| T1 | done | cbb1b06 | `selfhost/tools/rux/inventory.sh` reproduces `rux-inventory.md` | 1129 files, 285k lines |
| T2 | done | 1ba7a15 | `tests/rux/lines.ast` golden | lexer, parser, `--ast` |
| T3 | done | 1ba7a15 | `lines.rux` gives the same `.rl` bytes as `lines.rul` | lowering for the C0 subset |
| T4 | done | e591f8b | `check_rux.sh`: 10 tests (lines + 9 feature tests with expected `.rul`, `.rl` and program output) | `--bless` writes goldens; review the diff |
| T5 | done | e591f8b | `bootstrap.sh`: rux is the fifth stage tool (asm vfy x64 hdr rux), stage 2 == stage 3; `rulc x.rux out` works | |
| T6 | done | 9c4231c | `rulc x.rux out` reports a verifier error as `x.rux:LINE: ...`; `verr_recursion` test | uses `asm --lines` and the `# name:LINE` comments |
| T7 | done | 9c4231c | 11 must-fail tests (`.err`), 7 of them with `--no-check` output that asm or vfy rejects | scope, cap vs builtins, loop bound, arity, 4 params, 64 locals, types, 255 proofs |
| T8 | done (level 0) | b684734 | `check_rul2rux.sh`: files=1151 ok=904 fail=0 skipped=247 (asm rejects the original) converted_lines=4265 asm_lines=178867 | `cap`, `const` and leading `region_decl` proofs become Rux; the rest is one `asm { }` block |
| T9 | done (subset) | 0b5c250 | 31 rux tests pass (7 new: regmove, err_moved_use/join/loop/end/call/min; all must-fail ones also rejected by asm/vfy without the check) | typestate over `drop/move/new` only: use after move, if-join, loop back edge, call/return/end with a moved region; no leases yet. The rux check never runs on the `.rul` corpus, so the "no false positive on corpus" gate is covered only by the 31 Rux programs and the converted corpus (which is all `asm` blocks) |
| T10-T18 | not started | - | - | see final report |

| T9 corpus half | done | (next commit) | `rux --check` on the output of rul2rux for all 860 corpus files with converted lines: ok=860 bad=0; on the 24 positive tests/rux programs: no failure | converted content is only cap/const/region declarations, so this half is weak by construction || T10 | done (no index elision) | see git log | 34 rux tests; `port_vfy` (vf::b8, putc, puts, putin, dec with the original bodies from vfy.rul) gives the same `.rl` bytes as the hand file `port_vfy.hand` | `record` (verbatim, layout is asm's), `enum` (consts `Enum_member`, `Enum.COUNT`), `data name { K = "..." / hex "..." }` (one segment per group in order, `K.off`/`K.len`, `name[i]` = ConstDataLoad u8), dotted identifiers, `free`. Loop proofs are offset by the number of data groups (asm adds an implicit proof per data segment). NOT done: `r[i & MASK] @bound(N)` and constant-index elision (every index keeps its runtime check), `name.i64[i]`, `len(data)`, `record` field validation, the cli.rul port |
