# A C/C++ preprocessor in Rux: what exists and what is missing

This note comes from reading the source. Nothing in it was built or run.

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

## What is missing

### Sized integers as arena elements

`i8 i16 i32 u16 u32 u64` work as values (64-bit values whose range is proved), but an arena or channel element
cannot have one of these types: `sz_no_elem` in `rux/rx/size.rux` refuses it. A record field that is read or written
must be `i64` or `u8`.

A preprocessor does not need this to work: token kinds fit `u8`, and offsets and lengths fit `i64`. It is needed
because the port should have the same types as the C++ code. It is a change to the compiler, not to the library.
Still to be read before designing it: how the element width reaches `.rul`, the assembler, the verifier and `x64`,
and what the proof obligations say about a value loaded from such an arena (it must be known to be in range).

### Whole files and long output

`Bytes` is too small for a source file. The preprocessor should keep file text and output in its own `u8` arenas
that grow, and use `Bytes` only for one identifier or one path. An identifier or a path over 4096 bytes must be
reported as an error, not cut: `bytes::push` returns 0 and drops the byte when the buffer is full.

## Language points that shape the program

- A function takes at most 4 parameters that are not regions.
- `&&` and `||` evaluate both sides, so a bounds test cannot guard the right side.
- Loops need bounds, and every index is proved.
- A module's arenas are private; it takes the program's regions as parameters.

## Order of work

1. Sized arena elements, with tests in `rux/tests/rux/`.
2. Preprocessor: read a file, split it into preprocessing tokens, print them as FTLC does.
3. Object-like and function-like macros, `#` and `##`.
4. Conditionals and `#if` expressions.
5. `#include` with search paths and include guards.
6. System headers and predefined macros.

The preprocessor does not wait for the first item.
