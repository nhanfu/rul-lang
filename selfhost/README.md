# Self-hosting

The Rul compiler is being ported to Rul one part at a time. The Rust compiler stays the
reference: each ported part must produce the same bytes as its Rust counterpart.

| Part | Rul source | Rust reference | Check |
|------|------------|----------------|-------|
| `.rl` reader | `rl_reader.rul` | `RulProgram::from_rl_bytes` in `src/bytecode.rs` | `tests/selfhost_rl_reader.rs` |

## `.rl` reader

`rl_reader.rul` reads one `.rl` image on stdin, checks it in the same order as the Rust
reader, and prints either a dump of the decoded program (exit code 0) or the first error
(`ERR <Variant> [values]`, exit code 1). The dump format is described at the top of the file.

```sh
cargo run --release -- build selfhost/rl_reader.rul
./build/rl_reader < some_program.rl
cargo test --release --test selfhost_rl_reader -- --nocapture
```

The test builds the reader with the Rust AOT backend and runs it on about 66,500 images:
every `stdlib/*.rul` module, the reader itself, a few hand-written programs, 60 random valid
images, and systematic and random corruptions of all of them. Stdout and exit code must match
the Rust reader exactly. Every error variant the reader can return is covered.

Size: the reader logic is 373 Rul lines for 342 Rust lines (the 110-line `Opcode::from_u8`
match becomes a 256-byte table). With declarations, data and the dump printer the file has
742 code lines.
