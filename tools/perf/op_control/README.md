# Control flow and call opcodes: microbenchmarks

`sh rux/bootstrap.sh && python3 tools/perf/op_control.py` builds each `NAME.rux` and `NAME.c` here, checks that they
print the same value and times them. `gen.py` writes the programs.

Measured on a shared x86_64 container (4 CPUs), GCC and Clang from the system, median of 9 runs, `rulc --dev`.
"before" is `claude/perf-ftlc` at 18afe845; "best C" is the fastest of the three C builds. Read ratios, not times.

| program | opcodes | gcc -O2 | gcc -O3 | clang -O2 | Rux before | Rux | Rux / best C |
|---|---|---:|---:|---:|---:|---:|---:|
| loop | Loop, BrIf, Br, Block, End | 391 | 373 | 374 | 501 | 501 | 1.35 |
| loop_bound | Loop with `@bound` | 390 | 370 | 374 | 497 | 498 | 1.35 |
| br_exit | Br, BrIf to several depths | 167 | 65 | 142 | 308 | 154 | 2.36 |
| if_else | If, Else, End | 430 | 430 | 133 | 502 | 138 | 1.03 |
| if_min | If without Else | 157 | 156 | 169 | 543 | 147 | 0.94 |
| if_expr | If with a result | 139 | 121 | 144 | 501 | 136 | 1.12 |
| br_table | BrTable | 471 | 474 | 439 | 736 | 491 | 1.12 |
| call_small | Func, Call, Return, inlined | 249 | 250 | 246 | 306 | 312 | 1.27 |
| call_big | Call, not inlined | 384 | 388 | 385 | 388 | 336 | 0.88 |
| call_loop | Call of a function with a loop | 132 | 122 | 121 | 176 | 154 | 1.27 |
| call_args4 | CallArg | 402 | 403 | 404 | 403 | 402 | 1.00 |
| call_return | Return from inside a loop | 322 | 317 | 116 | 458 | 391 | 3.36 |
| recursion | recursive Call, with the stack checks | 11 | 11 | 16 | 77 | 52 | 4.86 |
| call_indirect | CallIndirect, unpredictable | 312 | 314 | 325 | 571 | 396 | 1.27 |
| call_indirect_same | CallIndirect, predictable | 126 | 126 | 126 | 534 | 192 | 1.53 |

Times are in ms.

## What is left

- `recursion`: GCC inlines the recursion into itself. Against `gcc -O2 -fno-inline -fno-optimize-sibling-calls` (25 ms)
  Rux takes 2.1 times as long: each frame saves its registers and stores live values around every call.
- `call_return`: Clang unrolls the search; GCC -O2 takes 322 ms.
- `br_exit`: GCC -O3 unrolls the inner loop; GCC -O2 takes 167 ms.
- `loop`: one multiply and the order of the two instructions that carry the value; not looked into further.
- The `hasher` port of `examples/ftlc` takes about 8 % longer (88 to 95 ms): more loops are now straight enough for
  `x6/oloop` to keep arena elements in registers, which does not pay in a loop of one or two trips. `intarith` goes
  from 37 to 25 ms; `sha256`, `scan` and `liveness` are unchanged.
