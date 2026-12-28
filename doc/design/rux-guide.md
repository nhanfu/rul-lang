# Rux guide

Rux is the readable source language of the selfhost tools. `rux < x.rux > x.rul` writes Rul text; `asm`, `vfy` and `x64` do the rest (`build/rulc x.rux out` runs all four). The compiler is `rux.rux`; the language is in the last section of `highlevel.md`, every decision in `rux-open-questions.md`, the opcode, directive and proof table in `rux-coverage.md`, the messages in `rux-diagnostics.md`, and the history in `rux-progress.md`.

## Before and after (`vf::putc` of the verifier)

The Rul text before the cut-over (`git show 7922876:rux/vfy.rul`):

```
Func vf::putc  # (1)
$n = RegionLoad i64x1 2 G_ERRL
$full = CmpLt 60000 $n
If $full
  Return 0
End
_ = RegionGrow 1 1
$b = Cast u8x1 %0
RegionStore u8x1 1 $n $b
$n1 = Add $n 1
RegionStore i64x1 2 G_ERRL $n1
End 0
```

the form of a Rux program (named regions, operators), which lowers to the Rul nodes:

```
region msg:     u8  slot 1 min 0 max 65536
region globals: i64 slot 2 len 256

fn putc(c: i64) -> i64 {
  let n = globals[G_ERRL]
  if 60000 < n { return 0 }
  grow(msg, 1)
  msg[n] = u8(c)
  globals[G_ERRL] = n + 1
  return 0
}
```

The `func_sig`, `func_region_effect` and `export func` lines are written by `rux`.

Rux has no raw forms. `rux` rejects `asm { }` blocks, `declare`, the function headers `@hdr`, `@label`
and `@raw`, the attributes `@id(N)` and `@slot(N)`, and the calls `op_`, `nd_`, `st_` and `un_` with
the name of a node: each is an error that says what to write instead.

## An error that must be handled

`res_open_at` takes the arguments of `sys_open_at` and gives a `SysResult`. It has to be matched once, and the `Err` arm has to exit or
return the error:

```
let r = res_open_at(AT_FDCWD, path, 0, n, O_RDONLY, 0)
switch r {
  SysResult.Ok(fd) => { sys_close(fd) }
  SysResult.Err(e) => { sys_exit(3) }
}
```

A function gives a `SysResult` with `fn f() -> SysResult` and `return SysResult.Ok(n)`, `return SysResult.Err(e)` or `return r`. The rules are
in `error-handling.md`, section 2.3. The other file and network calls have the same form: `res_read`, `res_write`, `res_close`, `res_stat`, `res_fstat`, and
`res_socket` to `res_eventfd` for `sys_socket` to `sys_eventfd`. `sys_open_at` stays for code that goes on after an error.

## Build and check

```sh
sh rux/bootstrap.sh                 # rux, asm, vfy, x64, hdr in three stages, then the other tools and `rul`
rux/build/rux name < x.rux > x.rul  # lower one file; --check (default), --no-check, --ast, --tokens, --target=any
rux/build/rulc x.rux out            # rux, asm, vfy, x64
```

Full check:

```sh
sh rux/bootstrap.sh && rux/build/rul test rux/tests/rux && sh rux/check_rul_test.sh && sh rux/check_test_drop.sh \
 && sh rux/check_docs.sh && sh rux/check_verify.sh && sh rux/check_rewrite.sh && sh rux/check_proof_cache.sh && sh rux/check_rux_coverage.sh \
 && sh rux/check_asm.sh rux/tests/asm/*.rul && sh rux/check_cli.sh && sh rux/check_cli_rux.sh \
 && sh rux/check_vfy.sh && sh rux/check_x64.sh && sh rux/check_aarch64.sh && sh rux/tier0/check_tier0.sh \
 && sh rux/tier0/check_tier0_f64.sh && sh rux/tools/check_tools.sh && sh rux/check_bench.sh && sh rux/check_rux_comments.sh
```

Test programs are in `rux/tests/rux`. Each one ends with a `# case` block that holds what the compiler must give for it (a refusal and its message, the Rul text, the hash of the `.rl` bytes, the output and exit code of the program, and so on; `rux-test.md`, section 6). `rul test rux/tests/rux` runs them, and `rul test --bless FILE` writes the expected texts of a case again from the compiler. A script that needs one expected text reads it with `sh rux/tests/case_part.sh FILE SECTION`, and one that makes it with another tool (`rux/tests/rux/zigref/gen.sh`) writes it with `sh rux/tests/case_set.sh FILE SECTION < TEXT`. A `test "NAME" { .. }` block in any `.rux` file is a test of its own that `rul test` runs (`rux-test.md`, sections 3 to 5). Modules (`use DIRECTORY.FILE`) are in `rux-modules.md`; `check_modules.sh` checks each library module alone.

To list the messages again: `grep -E '^\s*K_S[0-9]+ = "' rux/rux.rux` (the data groups of the compiler).

## Editing a tool

1. Edit `rux/<tool>.rux` (or `cli.rux`, `tier0/tier0.rux`, ...).
2. `sh rux/bootstrap.sh`; stage 2 and stage 3 must match.
3. Run the check of the tool (the full list above). A change that must keep the output byte for byte the same is checked by lowering both versions and comparing `asm` output (`rux < new.rux | asm | sha256sum`).
4. The seed `rux/seed-rux/rux` changes only when `rux.rux` starts to use a construct the seed does not know.

## `mut` at calls, `rul rewrite`

A call that writes a region argument is marked `set(mut r)`. A missing mark is a warning; a `mut` on an argument that is
only read is an error. `rul rewrite FILE...` adds the missing marks in place (`--check` only reports, exit 1). Run it
from the folder of the program.

## Converting Rul text

There is no converter. The Rul-to-Rux port was done once, file by file; the `.rux` sources are edited by hand.
