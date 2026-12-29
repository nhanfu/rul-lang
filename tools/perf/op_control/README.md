# Control flow and call opcodes: microbenchmarks

`sh rux/bootstrap.sh && python3 tools/perf/op_control.py` builds each `NAME.rux` and `NAME.c` here, checks that they
print the same value and times them. `gen.py` writes the programs.

Measured on a shared x86_64 container (4 CPUs), GCC and Clang from the system, median of 9 runs, `rulc --dev`.
"before" is `claude/perf-ftlc` at ec950768; "best C" is the fastest of the three C builds. Read ratios, not times.

| program | opcodes | gcc -O2 | gcc -O3 | clang -O2 | Rux before | Rux | Rux / best C |
|---|---|---:|---:|---:|---:|---:|---:|
| loop | Loop, BrIf, Br, Block, End | 314 | 314 | 315 | 418 | 419 | 1.33 |
| loop_bound | Loop with `@bound` | 315 | 315 | 315 | 418 | 418 | 1.33 |
| br_exit | Br, BrIf to several depths | 139 | 54 | 118 | 242 | 115 | 2.13 |
| if_else | If, Else, End | 360 | 362 | 112 | 429 | 119 | 1.06 |
| if_min | If without Else | 132 | 131 | 141 | 474 | 123 | 0.94 |
| if_expr | If with a result | 117 | 117 | 121 | 439 | 113 | 0.97 |
| br_table | BrTable | 398 | 397 | 368 | 641 | 407 | 1.11 |
| call_small | Func, Call, Return, inlined | 210 | 210 | 211 | 261 | 261 | 1.24 |
| call_big | Call, not inlined | 318 | 320 | 320 | 318 | 319 | 1.00 |
| call_loop | Call of a function with a loop | 111 | 102 | 102 | 147 | 146 | 1.44 |
| call_args4 | CallArg | 338 | 332 | 333 | 327 | 334 | 1.00 |
| call_return | Return from inside a loop | 262 | 262 | 95 | 387 | 366 | 3.83 |
| recursion | recursive Call, with the stack checks | 9 | 9 | 12 | 65 | 52 | 6.07 |
| call_indirect | CallIndirect, unpredictable | 261 | 262 | 271 | 473 | 319 | 1.22 |
| call_indirect_same | CallIndirect, predictable | 104 | 105 | 106 | 445 | 131 | 1.26 |

Times are in ms.

## What is left

- `recursion`: GCC inlines the recursion into itself. Against `gcc -O2 -fno-inline -fno-optimize-sibling-calls` (21 ms)
  Rux takes about 2.5 times as long: each frame saves its registers and stores live values around every call.
- `call_return`: Clang unrolls the search; Rux takes 1.4 times as long as GCC -O2.
- `br_exit`: GCC -O3 unrolls the inner loop; Rux is faster than GCC -O2.
- `loop`: one multiply and the order of the two instructions that carry the value; not looked into further.
- The `hasher` port of `examples/ftlc` takes longer (67 to 77 ms): `x6/oflow` removes unused labels before the loop
  passes, so more loops are straight enough for them to keep values in registers, which does not pay in a loop of one
  or two trips. Without that removal `hasher` is as before and `intarith` loses its gain (30 to 21 ms). `sha256`,
  `scan` and `liveness` are about the same.

## Tasks

A task has 8 MiB of stack and the optimizing generator's frames can be larger than the units they count for. A
program that starts tasks and whose call depth is not known when it is compiled (recursion, a call table, `@depth`)
is therefore written by the node by node generator (`x6/oanal`). Without this, `claude/perf-ftlc` at ec950768 ends
a deep recursion in a task with a segmentation fault (`rux/tests/rux/x64_flow_worker_loops.rux`).
