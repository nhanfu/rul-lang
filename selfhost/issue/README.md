# selfhost/issue: `rul report-issue` in Rul (WP-issue)

Rul port of the Rust `report-issue` command (`src/issue_report.rs`).

## Layout

- `parts/*.rul`: the source. Edit the parts, not the joined file.
- `gen.py`: joins the parts in name order into `report_issue.rul` (adds the `export func`,
  `func_sig` and `func_region_effect` lines from the `# NAME(args): ...` comments).
- `report_issue.rul`: the joined program. It is what `selfhost/build/rulc` compiles.

## Check

`selfhost/check_issue.sh` runs the port (built with `selfhost/build/rulc`, no Rust) on the 63 cases of
`selfhost/golden/issue/cases.txt`. Each case must match the Rust oracle output and exit code
(`selfhost/golden/issue/regen.sh` records them from `target/release/rul`). A case that needs a process
spawn or the network prints `UNSUPPORTED <reason>` and is not counted as a failure.

Status (commit with this file): 53 same, 0 different, 10 unsupported.

## Not ported yet

- Process spawn (no Rul opcode): `gh` for `preview` and `--submit`, and `git remote get-url origin`.
  Covers 9 of the 10 unsupported cases. Depends on the spawn opcode (`selfhost/design/mcp.md`, D-1).
- `err_no_origin`: needs a project directory check (open with `O_DIRECTORY`) and a message built from
  the `--project-dir` value. The port does not open files yet.
- `--file <path.rul|path.rl>`: needs the verifier and the transpiler inside the port (WP-decompile,
  `program_to_rul`). Blocked on P6.
- Redaction of secrets and home directories (`K_U6`), the fingerprint and the markdown body, and the
  submit gates: see `K_U2` in `parts/99_data.rul`.
