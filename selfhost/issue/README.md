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

Rul has no process opcode, so `git` and `gh` run with the C library's `fork()` and `execvp()`
(FFI), never through a shell (owner decision D-1 in `design/mcp.md`): the arguments are an array of
NUL-terminated strings, so nothing in a title or a path is ever parsed by a shell. In the child,
stdin is the body file (or `/dev/null`) and stdout and stderr go to files in a private temp
directory; the parent waits with `waitpid()` and reads them back (see `parts/70_proc.rul`). An
`execvp` failure is sent to the parent through a close-on-exec pipe and printed as Rust does
(`failed to spawn 'gh': No such file or directory (os error 2)`). A child killed by a signal is
reported as a signal, as Rust does. Descriptors for the child come from `open()` (FFI), because
`SysOpenAt` gives a handle of the runtime's own that `dup2()` cannot use.

## Not ported yet

- `--file <path.rul|path.rl>`: needs the verifier and the transpiler inside the port (WP-decompile,
  `program_to_rul`). Blocked on P6. The port prints `rul-selfhost: unsupported` and exits 2.
