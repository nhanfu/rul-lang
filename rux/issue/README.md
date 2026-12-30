# rux/issue: `rul report-issue` in Rux (WP-issue)

Note: the Rust toolchain (`src/issue_report.rs`, `target/release/rul`) and `rux/golden/issue/regen.sh` are not in this tree. The check below compares against the goldens recorded earlier. The sections describe the port as it was made.

Rux port of the Rust `report-issue` command (`src/issue_report.rs`), first written in Rul and
translated part by part (the Rul parts are removed; the translation kept their behaviour).

## Layout

- `parts/*.rux`: the source, 24 parts in name order. Edit the parts. Each is under 5000 lines; the
  joined program is about 7800 lines and is not committed.
- `bootstrap.sh` and `check_issue.sh` join them with `cat parts/*.rux` into a temporary
  `report_issue.rux` and build it with `rux/build/ruxc` (rux, asm, vfy, x64).
- `cls.py`: prints the K_CLS line of `parts/99_data.rux` (the byte classes of `cl(b, k)`).
- `parts/99_data.rux`: the message group `msg` and the offset and length constants `K_X_OFF` /
  `K_X_LEN` of each message (generated once from the former Rul data segment).

Differential: the Rux port and the former Rul port (the same cases as `check_issue.sh`, with the
old binary built from the Rul parts of commit 534cdf5) give the same stdout, stderr and exit code on
every case of `golden/issue/cases.txt`: 199 same, 47 different and 69 unsupported, in both
(the 47 differ from the Rust oracle in both; see the status below).

## Check

`rux/check_issue.sh` runs the port (built with `rux/build/ruxc`, no Rust) on the 144 cases of
`rux/golden/issue/cases.txt`. Each case must match the Rust oracle output and exit code
(`rux/golden/issue/regen.sh` records them from `target/release/rul`). `VIA_RUL=1` runs the same
cases through the driver (`rux/build/rul report-issue`).

The cases run with a stub `gh` (`rux/golden/issue/gh_stub.sh`). It never reaches the network:
a field `@GH=MODE` makes it replay `golden/issue/gh/MODE.*` (duplicate lists, bad JSON, a created
issue, failures, a killed process, and one mode that echoes the `gh issue create` arguments and body).
A field `@ORIGIN=URL` gives a case its own git fixture with that origin, for the remote URL forms.

Status (commit with this file): 315 same, 0 different, 0 unsupported (also with `VIA_RUL=1`). A random redaction check
(2,500 previews with secret-like inputs, port against the oracle) found no difference.

## MCP mode (`--mcp-stdin`)

The MCP server (`rux/mcp`, tool `rul_report_issue`) runs this program by full path with the one
argument `--mcp-stdin` (`parts/33_mcp.rul`). Stdin is then a binary request of 15 slots, each an
8-byte little-endian length (all bytes 255 for an absent slot) and the bytes: 0-10 the text fields
(category, title, summary, expected, actual, log, repo, target, project_dir, confirm token, reproducer
file), 11 the `.rul` source, 12 a load error found by the server, 13 the path to show in messages, 14 five
flag bytes (submit, user_confirmed, allow_duplicate, target code, redact the source). The program answers
as `--json` does. The server has already checked the arguments and confined the paths; this mode only
reads what the request names.

## How processes run

Rul has no process opcode, so `git` and `gh` run with the C library's `fork()` and `execvp()`
(FFI), never through a shell (owner decision D-1 in `doc/design/mcp.md`): the arguments are an array of
NUL-terminated strings, so nothing in a title or a path is ever parsed by a shell. In the child,
stdin is the body file (or `/dev/null`) and stdout and stderr go to files in a private temp
directory; the parent waits with `waitpid()` and reads them back (see `parts/70_proc.rul`). An
`execvp` failure is sent to the parent through a close-on-exec pipe and printed as Rust does
(`failed to spawn 'gh': No such file or directory (os error 2)`). A child killed by a signal is
reported as a signal, as Rust does. Descriptors for the child come from `open()` (FFI), because
`SysOpenAt` gives a handle of the runtime's own that `dup2()` cannot use.

## The reproducer (`--file`)

A path whose extension is `rl` (like Rust's `Path::extension`, any case) is an `rl_path`; any other
path is read at once like `read_bounded_rul_file` (at most 32768 bytes, UTF-8, with Rust's error
texts). The port has no loader or decompiler of its own, so it runs the Rul driver
`rul` that sits next to it (the directory of `/proc/self/exe`), the same way as `git` (no shell):

- `.rul` text: written to the private temp directory as `s.rul`; `rul inspect` prints the graph
  hash when the text assembles (with no hash the fingerprint uses the text, as in Rust).
- `.rl` file: `rul decompile` gives `program_to_rul` (over 32768 bytes is `BODY_TOO_LARGE`) and
  `rul inspect` the graph hash. A load error `format error: M` becomes `Malformed .rl binary at
  '<path>': [RUL-E0xx] M` (the code from `rul check --json`); any other load error becomes
  `Failed to load 'rl_path': ...`.

The text goes through `redact_rul_reproducer` (`parts/62_redact.rul`: `KEY=VALUE` secrets in
comments and strings, and outside them except after `$` or `%`) before the fingerprint and the
`## Minimal Reproducer` section of the body. The cases are the `f_*` lines of
`golden/issue/cases.txt`, with the files in `golden/issue/files`.

## Upstream triage

A report to `rul-lang/rul` with a category that needs a verified program (`differential_mismatch`,
`aot_codegen_error`, `roundtrip_mismatch`) is checked first, as `load_and_triage_reproducer` does
(`parts/39_triage.rul`). The port runs `rul check --json` on the reproducer: `--module` when the
program imports a symbol, `--shared` when it only exports one, plain otherwise. The imports and
exports come from the `LinkMeta` and `ExportMeta` sizes in `rul inspect` and from the `import`,
`export` or `link_meta hex` lines of `rul decompile`. For `.rul` text the port first assembles it
with the selfhost assembler `asm` next to it (also no shell) to get the `.rl` to decompile. A
`link_meta` that does not decode is refused with `RUL-E012` and the decoder's reason, as Rust does.

When the check fails, the report is refused with `REJECTED_UNVERIFIED_PROGRAM`: the text form adds
the code, hint and fix lines, and `--json` carries the `diagnostic` object of `rul check --json`.
For `.rul` text the message, hint, expected and actual fields go through the reproducer redaction
first. An `.rl` that does not load with a format error is refused with its format diagnostic.

The cases are the `f_up_*` lines of `golden/issue/cases.txt` (files `golden/issue/files/up_*`,
including two whose names start with `-`, which the port passes to the driver as `./-name`).

## Not ported yet

Nothing in `report-issue`. The port prints `rul-selfhost: unsupported` and exits 2 only when the
driver or assembler next to it cannot be run, or a module interface is past the 64 KiB it reads.
