# A real FTLC module in Rux: the liveness fixed point

The other ports in `examples/ftlc` are reduced benchmarks. This one replaces code in FTLC 0.5.0 itself and is measured
inside FTLC. Code: `examples/ftlc/real`.

## What was replaced, and why this piece

A profile of FTLC compiling itself (`-O3`, one thread, about 10 s) puts about 70 % of the samples in the IR passes,
11 % in register allocation and about 4 % in the parser. The raw lexer has 0.1 %, so replacing the lexer or a byte
scanner could not change compile time. The scanners and hashes are also inline functions with tiny inputs, where a call
into a library costs more than the work.

The piece replaced is the fixed point of the liveness dataflow of the register allocator (`solve_liveness` in
`src/backend/liveness.h`): bit sets per block, iterated with a work list until nothing changes. It is flat data in and
flat data out, and it runs once per function. It is also small: about 0.25 % of a compile. The pointer-based passes that
take more time would first need their data turned into arrays.

`liveness.rux` is the loop. `glue.h` writes the block graph as an index array in one pass over the blocks, calls the
library, and copies the result back. `patch.py` puts the call into a copy of the FTLC sources, under `-DFTL_RUX_LIVENESS`. `build.sh FTLC_DIR OUT`
builds both compilers with the released FTLC and the release flags; its `ftlc-base` is byte for byte the released
binary. If the sizes are above what the library takes (8 MiB of sets per call), or the call fails, the C++ loop runs.
None of the 7,287 calls of FTLC compiling itself fell back.

## Output is the same

- 21,773 `.c` and `.cpp` files found on the machine, `-S` at `-O0` and `-O3`: the 1,697 that compile as a single file
  give the same assembly in both compilers; the rest fail with the same exit code in both. No file differed, and no
  call fell back to the C++ loop.
- The 51 training programs of FTLC, linked at `-O0` and `-O3`: 102 identical executables.
- FTLC compiling itself: the same executable as the released one, also eight times in a row with all cores.

## Numbers

i7-1355U, pinned to one core with `taskset -c 0`, `-j1`, minimum of the runs. Other work ran on the machine, so wall
times of whole compiles moved by more than the difference looked for; counts and ticks are given instead.

**The kernel alone** (the 7,287 recorded inputs replayed in a program built by FTLC, minimum of 60): the Rux call, with
its export entry and the copy of the writable buffer in and out, now takes as long as FTLC's own loop.

| | ticks | time |
|---|---|---|
| C++ loop | 48.3 M | 18.5 ms |
| Rux call | 47.7 M | 18.3 ms |
| Rux call, first version | 1.17 times the C++ loop | |

**Inside FTLC** compiling itself it is still slower (time stamp counter ticks at 2.61 GHz, minimum of 9, the three
builds run in turn):

| | ticks | time | first version |
|---|---|---|---|
| C++ loop | 61.4 M | 23.5 ms | 61.4 M |
| Rux with the host's marshaling | 114.1 M | 43.7 ms | 133.7 M |
| of that, inside the call | 78.7 M | 30.2 ms | 87.3 M |
| of that, marshaling in `glue.h` | 35.4 M | 13.6 ms | 46.5 M |

So 1.86 times FTLC's own time, down from 2.18 in the same run. An earlier session measured 31 ms against 51 ms (1.6
times) for the first version: the ratio depends on the load of the machine, the order does not. Of the whole compile,
user instructions rise by 0.2 % (48.23 to 48.34 billion) and cycles are equal within 0.01 %.

**Parity inside FTLC is not reached and is not within reach for this module.** The call inside FTLC alone, with its
cold caches, takes longer than the whole C++ loop, and the host must still walk the block graph to write the indices
(about 6 ms of the marshaling, when measured alone). The C++ loop works on the graph as it is. No other hot part of
FTLC has flat input: the profile is IR passes and register allocation over pointer structures.

## What made the kernel faster

- `live_in` is kept in an arena of its own, so `out |= in` reads one arena and writes another, which the x86-64
  generator does four words at a time (SSE2). It is copied to the buffer at the end.
- That rewrite did not run in any library: it was off in a program where some arena can grow, and the library runtime
  has such arenas. `x6/oloop` no longer requires this (the loops read an arena's length when they run;
  `rux/tests/rux/x64_vector_grow.rux`).
- The second loop finds a change with `diff | (new ^ old)` in place of a branch and a store per word, and is skipped
  for the common case of one word per block.
- In the host: no `std::vector` for the graph, one offsets table, and buffers that are not set to zero.

The second loop is still one word at a time. Unrolling it in the source (2 and 4 words) did not make it faster.

## What is not verified

A `--shared` library gets no proof obligations, and the x86-64 code has no run-time checks. For `liveness.rux` nothing
checks:

- any index: into the graph (`gr`), the sets, `live_in` and `live_out` (`io`), the work list and the queued flags;
- any loop bound;
- what the graph holds. Successor and predecessor numbers come from the host and are used as indices.

The entry of the export does check the buffers (null, length, overlap, the maximum of each region). A wrong graph or a
mistake in the loop writes wrong memory inside the compiler. The same body built as a program (not a library) is refused
with 67 errors: 59 indices and 8 loop bounds (the first version had 49). It would need a guard or an invariant at
each place where an index is read from data, and a guard inside a word loop keeps it from being done four words at a
time. The library would still get no obligations (below), so this was not done.

## What Rux and its library interface lack for this

1. **A static object to link.** FTLC links only static programs and refuses a `.so` (`FTLC does not support shared
   libraries`). `rulc` writes only a `.so` or an executable. `glue.h` therefore carries the `.so` as bytes and loads it
   (about 40 lines, one relocation). An object file output (`--static-lib`, an ELF `.o` with a symbol per export) would
   remove the loader and the writable and executable mapping.
2. **A header.** The host declares the signature and `{int status; int64 value}` by hand.
3. **Obligations for libraries**, with contracts on the exports (`requires` on lengths and on the values in a buffer),
   so that the host's promises are stated and the body is proved from them.
4. **Writable buffers without a copy.** `buf_mut` copies in and out and is limited to 8 MiB.
5. **More buffers.** There are six argument registers and a buffer takes two, so three buffers is the most. `use` and
   `def`, and `live_in` and `live_out`, had to be joined, which costs a copy on each side.
6. Loop bounds stop at 1,000,000, so the work list loop is two nested loops.

No change to the compiler was needed.

## A bug in FTLC found on the way

FTLC 0.5.0 deletes a call through a pointer that returns a 16-byte struct when the program has no function that could be
the target, as with code made at run time. There is no diagnostic; the result reads as zeros. The first version of the
replacement compiled and ran like that: every training program came out different, which is how it was found. This
prints `0 0` with FTLC and `7 42` with g++:

```cpp
#include <sys/mman.h>
#include <cstdio>
#include <cstring>
struct R { int s; long v; };
int main() {
    unsigned char code[] = {0xb8,7,0,0,0, 0xba,42,0,0,0, 0xc3};  // mov eax,7; mov edx,42; ret
    void* m = mmap(nullptr, 4096, 7, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    memcpy(m, code, sizeof code);
    R r = reinterpret_cast<R (*)()>(m)();
    printf("%d %ld\n", r.s, r.v);
}
```

A `volatile` pointer does not help. `glue.h` jumps through the pointer in assembly.
