# Control flow and call opcodes: microbenchmarks

`sh rux/bootstrap.sh && python3 tools/perf/op_control.py` builds each `NAME.rux` and `NAME.c` here, checks that they
print the same value and times them. `gen.py` writes the programs.

Measured on a shared x86_64 container (4 CPUs), GCC and Clang from the system, median of 9 runs, `rulc --dev`.
"before" is `claude/perf-ftlc` at 5be97cb2; "best C" is the fastest of the three C builds. Read ratios, not times.

| program | opcodes | gcc -O2 | gcc -O3 | clang -O2 | Rux before | Rux | Rux / best C |
|---|---|---:|---:|---:|---:|---:|---:|
| loop | Loop, BrIf, Br, Block, End | 314 | 313 | 315 | 418 | 418 | 1.34 |
| loop_bound | Loop with `@bound` | 313 | 311 | 311 | 418 | 416 | 1.34 |
| br_exit | Br, BrIf to several depths | 137 | 53 | 116 | 263 | 113 | 2.12 |
| if_else | If, Else, End | 355 | 361 | 112 | 431 | 115 | 1.03 |
| if_min | If without Else | 131 | 131 | 141 | 463 | 123 | 0.94 |
| if_expr | If with a result | 116 | 116 | 120 | 430 | 113 | 0.97 |
| br_table | BrTable | 397 | 397 | 365 | 630 | 434 | 1.19 |
| call_small | Func, Call, Return, inlined | 203 | 207 | 206 | 261 | 253 | 1.25 |
| call_big | Call, not inlined | 319 | 313 | 316 | 318 | 314 | 1.00 |
| call_loop | Call of a function with a loop | 110 | 101 | 100 | 144 | 146 | 1.46 |
| call_args4 | CallArg | 332 | 336 | 332 | 325 | 329 | 0.99 |
| call_return | Return from inside a loop | 263 | 257 | 92 | 371 | 305 | 3.30 |
| recursion | recursive Call, with the stack checks | 8 | 8 | 12 | 64 | 54 | 6.58 |
| call_indirect | CallIndirect, unpredictable | 252 | 252 | 263 | 474 | 313 | 1.24 |
| call_indirect_same | CallIndirect, predictable | 106 | 106 | 106 | 444 | 157 | 1.48 |

Times are in ms.

## What is left

- `recursion`: GCC inlines the recursion into itself. Against `gcc -O2 -fno-inline -fno-optimize-sibling-calls` (21 ms)
  Rux takes 2.6 to 2.8 times as long: each frame saves its registers and stores live values around every call.
- `call_return`: Clang unrolls the search; Rux takes 1.16 times as long as GCC -O2.
- `br_exit`: GCC -O3 unrolls the inner loop; Rux is faster than GCC -O2.
- `loop`: one multiply and the order of the two instructions that carry the value; not looked into further.
- The `hasher` port of `examples/ftlc` takes a few percent longer (72 to 75 ms): more loops are now straight enough
  for `x6/oloop` to keep arena elements in registers, which does not pay in a loop of one or two trips. `intarith`
  goes from 29 to 20 ms; `sha256`, `scan` and `liveness` are about the same.

## Tasks

A task has 8 MiB of stack and the optimizing generator's frames can be larger than the units they count for. A
program that starts tasks and whose call depth is not known when it is compiled (recursion, a call table, `@depth`)
is therefore written by the node by node generator (`x6/oanal`). Without this, `claude/perf-ftlc` at 5be97cb2 ends
a deep recursion in a task with a segmentation fault (`rux/tests/rux/x64_flow_worker_loops.rux`).
