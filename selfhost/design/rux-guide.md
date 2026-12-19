# Rux guide

Rux is the readable source language of the selfhost tools. `rux < x.rux > x.rul` writes Rul text; `asm`, `vfy` and `x64` do the rest (`build/rulc x.rux out` runs all four). The compiler is `rux.rux`; the language is in the last section of `highlevel.md`, every decision in `rux-open-questions.md`, the opcode, directive and proof table in `rux-coverage.md`, the messages in `rux-diagnostics.md`, and the history in `rux-progress.md`.

## Before and after (`vf::putc` of the verifier)

The Rul text before the cut-over (`git show 7922876:selfhost/vfy.rul`):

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

The same function in `selfhost/vfy.rux` as the converter wrote it (the file in the repository today, comment included):

```
# putc(c): append byte `c` to the message buffer
fn vf::putc(c: i64) -> i64 @hdr {
  let n = r_globals[G_ERRL]
  if op_CmpLt(60000, n) {
    return 0
  }
  un_RegionGrow(1, 1)
  st_RegionStore("u8x1", 1, n, u8(c))
  r_globals[G_ERRL] = op_Add(n, 1)
  return 0
}
```

and the form a hand-written program uses (named regions, operators, no `op_`), which lowers to the same nodes:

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

The `func_sig`, `func_region_effect` and `export func` lines are written by `rux`. The raw `op_`/`un_`/`st_` forms are what is left of the old text in the converted files; replacing them with operators is a rewrite of readable code that does not change the `.rl` bytes.

## Build and check

```sh
sh selfhost/bootstrap.sh                 # rux, asm, vfy, x64, hdr in three stages, then the other tools and `rul`
selfhost/build/rux name < x.rux > x.rul  # lower one file; --check (default), --no-check, --ast, --tokens, --target=any
selfhost/build/rulc x.rux out            # rux, asm, vfy, x64
```

Full check:

```sh
sh selfhost/bootstrap.sh && sh selfhost/check_rux.sh && sh selfhost/check_rux_coverage.sh && sh selfhost/check_rul2rux.sh \
 && sh selfhost/check_asm.sh selfhost/tests/asm/*.rul && sh selfhost/check_cli.sh && sh selfhost/check_cli_rux.sh \
 && sh selfhost/check_vfy.sh && sh selfhost/check_x64.sh && sh selfhost/check_aarch64.sh && sh selfhost/tier0/check_tier0.sh \
 && sh selfhost/tier0/check_tier0_f64.sh && sh selfhost/tools/check_tools.sh && sh selfhost/check_bench.sh && sh selfhost/check_rux_comments.sh && sh selfhost/check_rux_check.sh
```

`check_rux.sh --bless NAME` rewrites the `.rul` and `.rl` goldens of a test; the markers of a test are `.ast .rul .rl .hand .err .nocheck .verr .out .in .code .skip .gold .conv .module .link .args .pre .runargs` (see the head of the script). Test programs are in `selfhost/tests/rux`.

To list the messages again: `grep -E '^\s*K_S[0-9]+ = "' selfhost/rux.rux` (the data groups of the compiler).

## Editing a tool

1. Edit `selfhost/<tool>.rux` (or `cli.rux`, `tier0/tier0.rux`, ...).
2. `sh selfhost/bootstrap.sh`; stage 2 and stage 3 must match.
3. Run the check of the tool (the full list above). A change that must keep the output byte for byte the same is checked by lowering both versions and comparing `asm` output (`rux < new.rux | asm | sha256sum`).
4. The seed `selfhost/seed-rux/rux` changes only when `rux.rux` starts to use a construct the seed does not know.

## Converting Rul text

`build/rul2rux < x.rul > x.rux` converts a file, `check_rul2rux.sh` proves that every `.rul` of the corpus gives the same `.rl` bytes after the round trip and prints how many lines stay in `asm { }`.
