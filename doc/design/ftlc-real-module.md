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

`liveness.rux` is the loop. `glue.h` turns the block graph into an index array, calls the library, and copies the result
back. `patch.py` puts the call into a copy of the FTLC sources, under `-DFTL_RUX_LIVENESS`. `build.sh FTLC_DIR OUT`
builds both compilers with the released FTLC and the release flags; its `ftlc-base` is byte for byte the released
binary. If the sizes are above what the library takes (8 MiB of sets per call), or the call fails, the C++ loop runs.
None of the 7,287 calls of FTLC compiling itself fell back.

## Output is the same

- 21,773 `.c` and `.cpp` files found on the machine, `-S` at `-O0` and `-O3`: the 1,697 that compile as a single file (746
  different contents; the rest fail for missing headers or the like, with the same exit code in both) give the same
  assembly in both compilers. No file differed.
- The 51 training programs of FTLC, linked at `-O0` and `-O3`: 102 identical executables.
- FTLC compiling itself: the same executable as the released one, also eight times in a row with all cores.

## Numbers

i7-1355U, pinned to one core with `taskset -c 0`, `-j1`, minimum of the runs. Other work ran on the machine, so wall
times are good to about 1 %.

| Compile | runs | C++ | Rux | difference |
|---|---|---|---|---|
| FTLC itself, `-O3` | 15 | 10,890 ms | 10,925 ms | +0.3 % |
| FTLC itself, `-O0` | 15 | 2,101 ms | 2,111 ms | +0.5 % |
| `all_headers.cpp`, `-O3` | 60 | 57.4 ms | 57.4 ms | +0.1 % |
| `algorithms.cpp`, `-O3` | 60 | 22.7 ms | 22.5 ms | -0.8 % |

User instructions for the first row rise by 0.26 % (48.11 to 48.24 billion). Peak memory rises from 1,304 to 1,314 MB.

The replaced part, in FTLC compiling itself: 7,287 calls, 96 blocks and 364 words of sets per call on average. Time
stamp counter ticks (2.61 GHz), minimum of 5:

| | ticks | time |
|---|---|---|
| C++ loop | 82 M | 31 ms |
| Rux, with the host's marshaling | 132 M | 51 ms |
| of that, inside the call | 84 M | 32 ms |
| of that, marshaling in `glue.h` (graph to arrays, sets copied together and back) | 48 M | 19 ms |

The same 7,287 inputs, recorded and replayed in a separate program built by FTLC (minimum of 60):

| | ticks | time |
|---|---|---|
| C++ loop | 51.8 M | 19.8 ms |
| Rux call (export entry, copy of the writable buffer in and out, loop) | 60.5 M | 23.2 ms |

So the Rux code with its boundary takes 1.17 times as long as FTLC's own code, and an export call with empty buffers
costs 51 ticks (20 ns). The larger loss is on the host side: the graph is made of pointers and must be rewritten as
indices for every call.

The replacement is not worth taking for speed: it makes this part slower, and the part is 0.25 % of a compile. It shows
that the path works and what it lacks.

## What is not verified

A `--shared` library gets no proof obligations, and the x86-64 code has no run-time checks. For `liveness.rux` nothing
checks:

- any index: into the graph (`gr`), the sets, `live_in` and `live_out` (`io`), the work list and the queued flags;
- any loop bound;
- what the graph holds. Successor and predecessor numbers come from the host and are used as indices.

The entry of the export does check the buffers (null, length, overlap, the maximum of each region). A wrong graph or a
mistake in the loop writes wrong memory inside the compiler. The same body built as a program (not a library) is refused
with 49 obligations the kernel cannot show: 43 indices and 6 loop bounds. It would need a guard or an invariant at each
place where an index is read from data.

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
