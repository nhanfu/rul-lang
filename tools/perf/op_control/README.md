# Control flow and call opcodes: microbenchmarks

`sh rux/bootstrap.sh && python3 tools/perf/op_control.py` builds each `NAME.rux` and `NAME.c` here, checks that they
print the same value and times them. `gen.py` writes the programs.

Measured on a shared x86_64 container (4 CPUs), GCC and Clang from the system, median of 9 runs, `ruxc --dev`.
"before" is `claude/perf-ftlc` at 6e98c176; "best C" is the fastest of the three C builds. Read ratios, not times.

| program | opcodes | gcc -O2 | gcc -O3 | clang -O2 | Rux before | Rux | Rux / best C |
|---|---|---:|---:|---:|---:|---:|---:|
| loop | Loop, BrIf, Br, Block, End | 315 | 315 | 315 | 418 | 419 | 1.33 |
| loop_bound | Loop with `@bound` | 315 | 315 | 314 | 414 | 418 | 1.33 |
| br_exit | Br, BrIf to several depths | 139 | 54 | 118 | 265 | 108 | 2.00 |
| if_else | If, Else, End | 354 | 352 | 112 | 456 | 115 | 1.02 |
| if_min | If without Else | 131 | 131 | 141 | 445 | 122 | 0.94 |
| if_expr | If with a result | 117 | 117 | 120 | 455 | 112 | 0.96 |
| br_table | BrTable | 398 | 399 | 369 | 418 | 435 | 1.18 |
| call_small | Func, Call, Return, inlined | 211 | 210 | 211 | 257 | 262 | 1.25 |
| call_big | Call, not inlined | 314 | 313 | 318 | 317 | 319 | 1.02 |
| call_loop | Call of a function with a loop | 111 | 102 | 102 | 147 | 147 | 1.44 |
| call_args4 | CallArg | 339 | 339 | 339 | 338 | 339 | 1.00 |
| call_return | Return from inside a loop | 270 | 270 | 98 | 376 | 382 | 3.89 |
| recursion | recursive Call, with the stack checks | 9 | 9 | 13 | 40 | 38 | 4.22 |
| call_indirect | CallIndirect, unpredictable | 263 | 264 | 273 | 437 | 318 | 1.21 |
| call_indirect_same | CallIndirect, predictable | 106 | 106 | 106 | 334 | 132 | 1.24 |

Times are in ms.

Calls and `switch` are those of `claude/perf-ftlc` (`x6/ocall`, `I_SWITCH`): `br_table` has the same machine code as
"before", and its difference is where the code lands. What this branch adds is in `x6/oflow` (short `If` arms become
`cmov`, then the jumps are tidied) and the two halves of `CallIndirect` (`I_TABIDX`, `I_CALLI`).

## What is left

- `recursion`: GCC inlines the recursion into itself. Against `gcc -O2 -fno-inline -fno-optimize-sibling-calls` (21 ms)
  Rux takes about 1.8 times as long.
- `call_return`: Clang unrolls the search; Rux takes 1.4 times as long as GCC -O2.
- `br_exit`: GCC -O3 unrolls the inner loop; Rux is faster than GCC -O2.
- `loop`: one multiply and the order of the two instructions that carry the value; not looked into further.
- The `hasher` port of `examples/ftlc` takes a few percent longer (70 to 74 ms): `x6/oflow` removes unused labels
  before the loop passes, so more loops are straight enough for them to keep values in registers, which does not pay
  in a loop of one or two trips. `intarith` goes from 28 to 18 ms by the same removal; the other ports are about the
  same.

## Tasks

A task has 8 MiB of stack and the optimizing generator's frames can be larger than the units they count for. A
program that starts tasks and has a function that checks its call stack (recursion, `@depth`, a chain too deep) is
therefore written by the node by node generator (`x6/oanal`). The thread of a task starts the count of the call stack
anew (`rux/rt/sys.S`): without that, `claude/perf-ftlc` at 6e98c176 ends any recursion in a task with trap 78
(`rux/tests/rux/x64_flow_worker_loops.rux`).
