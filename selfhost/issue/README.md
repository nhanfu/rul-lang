# selfhost/issue: `rul report-issue` in Rul (WP-issue)

Rul port of the Rust `report-issue` command (`src/issue_report.rs`).

## Layout

- `parts/*.rul`: the source. Edit the parts, not the joined file.
- `gen.py`: joins the parts in name order into `report_issue.rul` (adds the `export func`,
  `func_sig` and `func_region_effect` lines from the `# NAME(args): ...` comments).
- `report_issue.rul`: the joined program. It is what `selfhost/build/rulc` compiles.

## Check

`selfhost/check_issue.sh` runs the port (built with `selfhost/build/rulc`, no Rust) on the 144 cases of
`selfhost/golden/issue/cases.txt`. Each case must match the Rust oracle output and exit code
(`selfhost/golden/issue/regen.sh` records them from `target/release/rul`). `VIA_RUL=1` runs the same
cases through the driver (`selfhost/build/rul report-issue`).

The cases run with a stub `gh` (`selfhost/golden/issue/gh_stub.sh`). It never reaches the network:
a field `@GH=MODE` makes it replay `golden/issue/gh/MODE.*` (duplicate lists, bad JSON, a created
issue, failures, a killed process, and one mode that echoes the `gh issue create` arguments and body).
A field `@ORIGIN=URL` gives a case its own git fixture with that origin, for the remote URL forms.

Status (commit with this file): 144 same, 0 different, 0 unsupported. A random redaction check
(2,500 previews with secret-like inputs, port against the oracle) found no difference.

## How processes run

Rul has no process opcode, so `git` and `gh` run through the C library's `system()` (FFI), with
the body in a private temp file and the output read back from files (see `parts/70_proc.rul`).
A status above 128 is reported as a signal, as Rust does for a killed child.

## Not ported yet

- `--file <path.rul|path.rl>`: needs the verifier and the transpiler inside the port (WP-decompile,
  `program_to_rul`). Blocked on P6. The port prints `rul-selfhost: unsupported` and exits 2.
