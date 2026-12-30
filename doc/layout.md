# Layout of the repository

| Folder or file | Holds | Before |
|---|---|---|
| `rux/` | core Rux: compiler, runtime, backends, proof kernel, math library, the Rux tools behind `rul` subcommands, Rux tests, golden outputs, the gate scripts `check_*.sh` | `selfhost/` |
| `tools/editors/` | word list, VS Code extension, language server, editor tests | `editors/` |
| `tools/bench/` | the RUL50 benchmark | `bench/` |
| `tools/perf/` | performance programs | `perf/` |
| `tools/lean/` | the Lean proofs and the Lean checker | `lean/` |
| `tools/crosskernel/` | the second checker in Python and its comparison tools | `selfhost/crosskernel/` |
| `tools/cost/` | tests of the cost clauses and the counting interpreter | `selfhost/cost/` |
| `doc/` | language documents, roadmap, changelog, the self-hosting plan and test list | `docs/`, `ROADMAP.md`, `CHANGELOG.md`, `selfhost/PLAN.md`, `selfhost/TESTS.md` |
| `doc/design/` | design documents and the report of the cross-checker | `selfhost/design/`, `selfhost/crosskernel/REPORT.md` |
| `doc/lean/` | the two documents of the Lean project | `lean/L1.md`, `lean/CORPUS.md` |
| `doc/assets/` | the images of `README.md` | `assets/` |
| `stdlib/`, `packages/`, `examples/` | unchanged: they are part of the language | |
| root | `README.md`, licences, `NOTICE`, `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, `TRADEMARK.md`, `CITATION.cff`, `install.sh`, `.zenodo.json` | |

The folder `tests/` is gone: its only file, a golden output, was moved to `rux/golden/` and later removed (no check read it).

## Choices that are not obvious

- **`rux/tools/` stays in `rux/`.** `decompile` and `link` are subcommands of `rul`, so they are part of the toolchain and not of the tooling around it.
- **`rux/math/` stays in `rux/`.** It is a library that programs use.
- **The gate scripts stay in `rux/`, also those that test a folder of `tools/`** (`check_editor.sh`, `check_cost.sh`, `check_crosskernel.sh`). One place lists every gate. `check_lean.sh` was already inside `crosskernel/` and moved with it.
- **A `README.md` stays beside the code it describes**, for example `rux/proof/README.md`, `rux/golden/README.md`, `tools/editors/README.md`. The same holds for `rux/golden/FROZEN.md`, `rux/golden/vfy/UNSUPPORTED.md` (its hash is checked), `examples/employee/RULES.md` and `tools/bench/rul50/isa_card.md`.
- **The golden folders that mirror source paths moved with the sources**, for example `rux/golden/x64/out/tools/bench/rul50/`. The gate scripts compute the golden path from the source path.
- **`doc/prior_art/` is not edited.** Its `.sha256` files name `docs/...` paths. They are time-stamped evidence of the files as they were.
- **`install.sh`, `.zenodo.json` and `.agents/` stay at the root.** The install address is published, and the other two are found there by outside tools.
- **`selfhost` still appears where it is not a path of this tree:** the message prefix `rul-selfhost:`, the workflow `.github/workflows/selfhost.yml` and its branch names, the word for self-hosting in prose, the names of the test programs `selfhost_rl_reader` (named after a removed Rust test), and `rux/check_rux_comments.sh`, which reads old sources from the git history.

## Not done

The `.rux` files over 2000 lines are not split. See `doc/design/plan-history.md`, section 2.4.
