# Rux progress log

Update per task: status, commit, gate result, blockers. Run everything with `sh selfhost/bootstrap.sh && sh selfhost/check_rux.sh`.

| Task | Status | Commit | Gate | Notes |
|---|---|---|---|---|
| T0 | done | see git log | answers cite `src/verifier.rs` lines (`rux-open-questions.md`) | `@bound` is verified by `vfy` for constant and `x & MASK` indexes only |
| T1 | done | see git log | `selfhost/tools/rux/inventory.sh` reproduces `rux-inventory.md` | 1129 files, 285k lines |
| T2 | done | see git log | `tests/rux/lines.ast` golden | lexer, parser, `--ast` |
| T3 | done | see git log | `lines.rux` gives the same `.rl` bytes as `lines.rul` | lowering for the C0 subset |
