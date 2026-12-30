# Arena and constant data microbenchmarks

One program per opcode of the `.rl` sections 3.4 (growable arenas) and 4 (ownership, constant data), plus the wide
loads and byte scans of `.rl` 1.2, each beside the same work in C.

```sh
sh rux/bootstrap.sh
python3 tools/perf/memops/run.py            # --runs=N, --only=name,name, --build=DIR
```

The Rux side is built with `ruxc --dev`: every run-time check stays, the proof step is skipped. The C side has no
bounds checks unless the work itself needs one. `drop`, `free`, `move` and `grow1_*` put a memory barrier in the C
loop, or gcc removes the work. `count_byte` and `find_byte3` are compared with byte loops (gcc vectorizes
`count_byte` at -O3), `find_byte` with a byte loop and with glibc `memchr` (`find_byte_long_memchr`).

## Numbers

x86_64, 4 vCPU Intel Xeon 2.1 GHz (shared VM, about 10% noise), gcc 14, median of 7 runs. "before" and "after" are
Rux time divided by the faster of gcc -O2 and -O3; "before" is `claude/perf-ftlc` at 2afb65e7 (median of 5). After
the merge of `claude/perf-ftlc` at 18afe845 a second run gave the same numbers within the noise.

| Opcode | Benchmark | before | after |
|---|---|---:|---:|
| `RegionNew` (0x60) | `new_8` / `new_64` / `new_4k` | 5.41 / 1.09 / 1.01 | 1.54 / 0.97 / 0.95 |
| `RegionGrow` (0x61) | `grow1_u8` / `grow1_i64` / `grow_push_fn` | 1.92 / 1.85 / 2.96 | 0.43 / 0.42 / 0.55 |
| `RegionLen` (0x62) | `len` | 1.01 | 0.99 |
| `RegionLoad` (0x63) | `load_u8` / `load_i64` / `load_u8_dep` | 1.05 / 1.08 / 0.98 | 1.01 / 1.10 / 1.00 |
| `RegionStore` (0x64) | `store_u8` / `store_i64` | 1.38 / 1.08 | 1.10 / 1.07 |
| `RegionFree` (0x65) | `free` | 5.47 | 1.15 |
| `RegionLease`, `RegionEndLease` (0x66, 0x67) | `lease` | 1.03 | 1.01 |
| `RegionMove` (0x68) | `move` | 1.72 | 0.86 |
| `RegionDrop` (0x69) | `drop` (drop, new of 1, load, store) | 13.9 | 2.69 |
| `ConstDataLen` (0x08) | `cdata_len` | 0.99 | 0.97 |
| `ConstDataLoad` (0x09) | `cdata_load_u8` / `cdata_load_i64` | 0.99 / 1.09 | 1.00 / 1.13 |
| `LoadLE32`, `LoadLE64`, `LoadBE32` | `load_le32` / `load_le64` / `load_be32` | 1.12 / 1.10 / 1.19 | 0.97 / 0.95 / 1.02 |
| `FindByte` | long / long vs `memchr` / short | 0.10 / 2.99 / 0.58 | 0.06 / 1.83 / 0.56 |
| `CountByte` | `count_byte_long` | 0.30 | 0.28 |
| `FindByte3` | long / short | 0.15 / 0.78 | 0.14 / 0.80 |

## What changed

- `RegionNew`, `RegionGrow`, `RegionFree`, `RegionDrop` and `RegionMove` are instructions of the optimizing backend
  (`x6/oemit`), with the checks of the old generator. They use `rax`, `rcx`, `rdx` only, so no live register is
  stored around them, and functions that hold them can be inlined.
- Zeroing: 16 byte stores up to 128 bytes, `rep stosb` above; a small known length is written out.
- Whether an arena keeps its declared length is now per arena: one `grow`, or a `lease`, no longer turns off the
  constant bounds of every arena in the program.
- Wide loads of an arena of fixed length compare with a number and load into the result register.
- `u8(x & 255)`, and `u8(x)` that goes straight into a store, take no instruction.
- `FindByte` goes 64 bytes a step after the first 16 (still SSE2).

## Left

- `drop` (2.7) and `new_8` (1.5): the length, base and elements go through memory, which gcc forwards away.
- `find_byte` against glibc `memchr` (1.8): `memchr` uses AVX2 or wider, this code is SSE2.
- `RegionIndexInBounds` and `ConstDataInBounds` proofs are still checked at run time by this backend.
- Programs with channels, tasks, FFI or vectors, PE files and aarch64 use the older generators, which only get the
  faster `find_byte` (x86_64).
