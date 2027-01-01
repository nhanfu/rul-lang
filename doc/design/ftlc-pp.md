# A C/C++ preprocessor in Rux: what exists and what is missing

The code described here moved to the `rux-port` branch of https://github.com/nhanfu/ftlc, under `rux/pp/`; the paths below are the old ones.

The preprocessor is written: `examples/ftlc/pp/pp.rux`, with the module `parts/core.rux` and its parts. `ruxc` proves it,
so its indexes are checked at build time. It is a module because only a module has parts, and parts share arenas without
passing them as parameters; one file would be over the limit of 2000 lines.

## Goal

Write the preprocessor as a standalone Rux program in `examples/ftlc/pp/`: source files in, preprocessed text
out, compared byte for byte with what FTLC prints with `-E`.

## What the standard library already has

The function headers are in `doc/design/rux-stdlib.md`.

| C++ type | Rux module | Limits seen in the source |
|---|---|---|
| `std::vector<T>` | `zig.array_list` (`ArrayList<T>`) | `ensure` refuses more than 4194304 elements; all blocks share one store of at most 4194304 words |
| short byte string | `zig.bytes` (`Bytes<u8>`) | fixed 4096 bytes |
| many strings | `rux.strpool`, `rux.str` | a text holds at most 65536 bytes, a pool 1024 rows |
| `std::unordered_map<std::string, ..>` | `zig.string_map` (`StringMap<T>`) | at most 131072 entries; keys come from `Bytes`, so at most 4096 bytes; values read and written as `i64` |
| `std::unordered_map`, `std::set`, deque, bit sets | `zig.hash_map`, `zig.array_hash_map`, `zig.deque`, `zig.bit_set` | not checked for this port |

Dynamic memory is `zig.store`: blocks and row tables over one growing `i64` arena.

So no new vector, string or map module is needed to start. `StringMap` also serves as the interner for macro
names: `get_or_put` returns the index of the key, and that index does not move while nothing is removed
(`swap_remove` and `ordered_remove` move entries, so an undefined macro must be marked in its value, not removed).

## What was missing

### Sized integers as arena elements (added)

`i8 i16 i32 u16 u32 u64` now work as arena elements, in arena declarations and parameters. The front end stores such an
arena as `i64` cells and narrows the value after every load, so `.rul`, the verifier and the backend are unchanged and a
cell takes 8 bytes, not the size of the C++ type. `op=` on such an element is refused.

Still without sized types: channel elements, record fields (`i64` or `u8`) and generic type arguments, so there is no
`ArrayList<i32>`. A vector of sized values is an `ArrayList<i64>` whose values are converted with `i64(x)` and
`truncate_i32(v)`.

### Whole files and long output

`Bytes` is too small for a source file. The preprocessor should keep file text and output in its own `u8` arenas
that grow, and use `Bytes` only for one identifier or one path. An identifier or a path over 4096 bytes must be
reported as an error, not cut: `bytes::put` returns 0 and drops the byte when the buffer is full (`bytes::push` gives `Err(ENOMEM)`).

## Language points that shape the program

- A function takes at most 4 parameters that are not regions.
- `&&` and `||` evaluate both sides, so a bounds test cannot guard the right side.
- Loops need bounds, and every index is proved.
- A module's arenas are private; it takes the program's regions as parameters.

## The preprocessor

```sh
rux/build/ruxc examples/ftlc/pp/pp.rux pp
pp [--predef FILE] [-I DIR] [-D NAME[=VALUE]] FILE
sh examples/ftlc/pp/check.sh FTLC pp [FILE...]     # compare with FTLC -E, byte for byte
```

`--predef` takes the output of `FTLC -E -dM` for an empty file of the same language; `check.sh` makes it at each run, so
no copy of it is kept here. It handles object-like and function-like macros with `#`, `##`, variadic arguments and
`__VA_OPT__`, the conditionals and `#if` expressions, `#include` with `-I` and `#pragma once`, the built-in macros, and
the layout of FTLC's output (line markers, spacing, the list of standard headers).

Measured against an FTLC built from its own sources:

| Inputs | Identical | Different |
|---|---|---|
| `tests/` of the port | 16 | 0 |
| the example programs of `examples/ftlc` (those FTLC accepts) | 14 | 0 |
| FTLC's sources (`.cpp` and `.h`, `-I` their root; those FTLC accepts) | 155 | 0 |

Files that FTLC itself refuses are not counted. The 8 one-line differences of the first port are fixed: FTLC defines
its x86 intrinsic macros (`_mm_extract_epi16` and the rest) for a unit that includes an x86 header, and an invalid
universal character name ends an identifier. The macros are read from the file given by `--intrinsics`, which
`check.sh` makes with `ftlc -E -dM`, because `-dM` of an empty file does not list them.

Not compared or not done:

- Error messages and warnings. The port stops at the first error with a short message.
- Options of FTLC: `-U`, `-include`, `-std=` and `-ansi` are done, with these limits. `-include NAME` as a relative name
  needs `--cwd DIR` (the program cannot ask the system for its directory) and is not searched in `-I` dirs. `-std=`
  sets `__STDC_VERSION__`, `__cplusplus` (C++26), `__STRICT_ANSI__`, `restrict` for C89, and the C macros of
  `stdalign.h`, `threads.h`, `iso646.h` and `stdbool.h` before C23; every other macro that depends on the standard
  comes from `--predef`, which `check.sh` makes with the same `-std=`. Other FTLC options are not done.
- `#embed`, `#include_next`, modules, and trigraphs.
- A standard header that FTLC does not know is not refused. In a skipped group, only the C headers named in `W_CHDRS`
  and names without `.` and `/` are listed.
- Sizes are fixed arenas: 16 MiB of text and of output, 1048576 tokens, 201 nested files.
- Speed: on 60 FTLC source files it took about twice the time of `FTLC -E` (1.7 s against 0.9 s, one run).

Found on the way, fixed or worth knowing:

- `ruxc` checked each part file alone, where it has no arenas, so a part that used a record arena of its module was
  refused. Fixed in `rux/bootstrap.sh`; `check_modules.sh` tests it.
- The reader of proof obligations refuses numbers above 16777216, so an arena of the port cannot be larger than that.
- Record arenas of the port have a fixed `len`: no guard form on `len` of a growing record arena was found that the proof
  accepts.
