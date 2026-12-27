# L0 against the `check_summary.sh` corpus

Run of 2026-12-23. `rux-lang` at `6c2f84e`, L0 at `7a17202`.

## Method

For each corpus program that L0 can express, the `exe` binary (`asm | vfy | x64`, run with empty stdin) and the Lean
interpreter are compared on the exit code and stdout. Stdout of a binary is the 8-byte result of the entry function,
or the bytes of the output region. The corpus is Rul text, so a translator (Rul `.rl` to the L0 AST) stands between
them. It is not in any repository: `~/.claude/jobs/1082fd7b/tmp/l0/` (`python3 compare.py`). It is trusted and unverified.

What the translator does that is not one node to one L0 construct:

- A region has the fixed size of its single constant `RegionNew` in the entry function, when nothing uses it before;
  otherwise its declared minimum (0 for the input region).
- `Block { Loop { c; BrIf 1; body; Br 0 } }` becomes an L0 `while`. A loop without `@bound` gets fuel 1000000.
- Other `Block`, `Loop`, `If`, `Br`, `BrIf` become a branch-depth variable with `ite` and `while`.
  Trap 70 is then reached through `while 1 @bound(0) {}`.
- `RegionLease` and `RegionEndLease` are dropped (compile time only).

## Result

| | case lines | programs |
|---|---|---|
| compared and matching | 83 | 83 |
| mismatch | 0 | 0 |
| unsupported | 986 | 476 |
| total | 1069 | 559 |

The 986 unsupported lines: 559 `module` and 22 `shared` lines (no executable; a program's `exe` line is counted
separately), and 405 `exe` lines:

| `exe` lines | first reason found |
|---|---|
| 153 | arenas, columns, f64 and other value opcodes |
| 109 | syscalls |
| 67 | constant data or FFI section |
| 31 | channels and tasks |
| 23 | region resizing or drop, or trap 74 |
| 14 | u8 |
| 5 | recursion |
| 3 | `x64` cannot compile it, so there is no binary |

The exit codes of the 83 matches: 0 (65), 70 (3), 71 (5), 72 (10).

`summary.txt` has 1209 lines. 140 of them name `.rul` files that are no longer in the tree; `check_summary.sh`
counts them as "unsupported". The 1069 are the lines whose file exists.

The four `.rux` sources of the corpus are all outside L0 (constant data).

## What this does not check

- No case has `requires` or `ensures` (exit 63), and none has `R[i] op= v`.
- Binaries give no access trace, so the trace of L0 is not compared.
- Few cases reach each construct: `call` 8, `store` 7, `read` 11, `while` 7.

## Control of the harness

Mutations of the generated Lean file change results: `add` to `sub` (31 cases differ), `div` to `rem` (3), `shr` to
`sar` (2), removing the trap-70 loop (3), fuel 1 for unbounded `while` (2).
