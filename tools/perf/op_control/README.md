# Control flow and call opcodes: microbenchmarks

`sh rux/bootstrap.sh && python3 tools/perf/op_control.py` builds each `NAME.rux` and `NAME.c` here, checks that they
print the same value and times them. `gen.py` writes the programs.

Measured on a shared x86_64 container (4 CPUs), GCC and Clang from the system, median of 9 runs, `rulc --dev`.
"before" is `claude/perf-ftlc` at 9a7b8eed; "best C" is the fastest of the three C builds. Read ratios, not times.

| program | opcodes | gcc -O2 | gcc -O3 | clang -O2 | Rux before | Rux | Rux / best C |
|---|---|---:|---:|---:|---:|---:|---:|
| loop | Loop, BrIf, Br, Block, End | 314 | 313 | 312 | 404 | 409 | 1.31 |
| loop_bound | Loop with `@bound` | 307 | 306 | 307 | 417 | 411 | 1.35 |
| br_exit | Br, BrIf to several depths | 139 | 53 | 118 | 264 | 114 | 2.15 |
| if_else | If, Else, End | 359 | 357 | 110 | 418 | 112 | 1.02 |
| if_min | If without Else | 129 | 127 | 136 | 457 | 120 | 0.95 |
| if_expr | If with a result | 112 | 113 | 118 | 430 | 113 | 1.01 |
| br_table | BrTable | 392 | 398 | 368 | 633 | 434 | 1.18 |
| call_small | Func, Call, Return, inlined | 209 | 205 | 208 | 260 | 258 | 1.26 |
| call_big | Call, not inlined | 319 | 317 | 306 | 317 | 305 | 1.00 |
| call_loop | Call of a function with a loop | 106 | 98 | 97 | 140 | 140 | 1.45 |
| call_args4 | CallArg | 323 | 326 | 325 | 327 | 322 | 1.00 |
| call_return | Return from inside a loop | 262 | 269 | 97 | 384 | 311 | 3.22 |
| recursion | recursive Call, with the stack checks | 8 | 9 | 13 | 65 | 58 | 6.97 |
| call_indirect | CallIndirect, unpredictable | 259 | 261 | 272 | 476 | 324 | 1.25 |
| call_indirect_same | CallIndirect, predictable | 106 | 106 | 106 | 444 | 157 | 1.49 |

Times are in ms.

## What is left

- `recursion`: GCC inlines the recursion into itself. Against `gcc -O2 -fno-inline -fno-optimize-sibling-calls` (21 ms)
  Rux takes 2.6 to 2.8 times as long: each frame saves its registers and stores live values around every call.
- `call_return`: Clang unrolls the search; Rux takes 1.2 times as long as GCC -O2.
- `br_exit`: GCC -O3 unrolls the inner loop; Rux is faster than GCC -O2.
- `loop`: one multiply and the order of the two instructions that carry the value; not looked into further.
- The `hasher` port of `examples/ftlc` takes a few percent longer (72 to 75 ms): more loops are now straight enough
  for `x6/oloop` to keep arena elements in registers, which does not pay in a loop of one or two trips. `intarith`
  goes from 30 to 20 ms; `sha256`, `scan` and `liveness` are about the same.

## Tasks

A task has 8 MiB of stack and the optimizing generator's frames can be larger than the units they count for. A
program that starts tasks and whose call depth is not known when it is compiled (recursion, a call table, `@depth`)
is therefore written by the node by node generator (`x6/oanal`). Without this, `claude/perf-ftlc` at 5be97cb2 ends
a deep recursion in a task with a segmentation fault (`rux/tests/rux/x64_flow_worker_loops.rux`).
