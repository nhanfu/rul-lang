# Splitting a file that shares state: design

Status: option (c), part files, was accepted, built and then DROPPED by the user on 2026-12-27 (section 7). The way taken now: take the independent pieces of the long files out as real modules (D-N7, D-N8, D-N10 unchanged), one at a time; a piece that shares state stays in its file until a module can share state (option (a) or (b), not designed yet). Sections 1 to 6 are kept as the record of the choice.

## 1. The problem

Phase 0 of the split (master plan, section 2.4) took the SHA-256 code out of `rux/aarch64.rux` as a module and failed. Each of the twelve files over 2000 lines has one `data` block, one `cap` line and 7 to 21 regions that all its functions read and write. A module cannot reach them:

- D-N5: a file sees only its own items, its modules and the built-ins;
- D-N7: a region of a module is private, and a module exports no region;
- D-N8: the compiler gives the slots of module regions; a module cannot write `slot`, so it cannot hold the `input` and output regions of a tool;
- D-N10: a module holds no `cap`, `data`, `export` or `extern`.

A module is the right tool for a library (its data can only be broken by its own functions). The split needs something else: one unit of code in several files.

## 2. What the split must keep (from master plan, section 2.1)

- Every expected output byte for byte: bootstrap stage 2 equal to stage 3, the golden outputs, every gate count of section 3.
- The obligations and the trust table of the kernel: a split changes the layout of the sources, not the rules.
- Errors name the file and line where the code is (`rulc` turns `# prog.rux:LINE` comments into places; the language server publishes them for that file).

## 3. Options

| Option | What it is | Cost | Keeps section 2? |
|---|---|---|---|
| (a) exported region | `pub region` in a module, read as `mod::r[i]` | breaks the reason of D-N7 for every module; the slots stay the compiler's (D-N8), so `input` and output regions still cannot move | the program still holds the state, so a split moves only functions; the names of the moved functions change (`aarch64::` instead of `cg::`), so the output bytes change |
| (b) region parameter | `fn f(r: region u8)`, a region passed by its slot | new type in the parser, the lowering, the verifier (a call with a slot operand) and the kernel (bounds from `len(r)`) | changes the trusted part; the largest change |
| (c) part file | the unit names `part DIR.FILE`; the file is more text of the same unit, not a module | the module loader learns a second kind of file; a part has no scope of its own | yes, if the parts are read in the order they are named: same unit, same names, same regions, same obligations |
| (d) no split | the twelve files stay exceptions | none now; the files keep growing | yes |

## 4. Recommendation: (c), part files

A part is text of the unit that names it, kept in another file:

1. A program, a package or a module may write `part DIR.FILE` at the top, after `cap` and before its items. The file `DIR/FILE.rux` is found as a module file is (D-N11 search), and the rule of C1 holds (no file in the folder of a dependency).
2. A part holds only `fn`, `const`, `enum`, `struct` and `impl` items; no `cap`, `data`, `region`, `entry`, `export`, `extern`, `use` or `part`. The unit keeps its `data` block, its regions and its `use` lines in its main file, so the place of the state does not move.
3. The items of a part belong to the unit: same qualifier (`cg::sha_init` stays `cg::sha_init`), same regions, same `data`. The compiler reads the parts after the main file, in the order of the `part` lines, so the lowered `.rul` is the same text as before the split; that is what keeps the bootstrap and the golden outputs.
4. A file is the part of one unit only. A second `part` line for it, or a `use` of it, is an error (no copy of code, no second view of the state).
5. Places: the `# FILE:LINE` comments name the part file, so `rulc` and the language server report the error where it is. The language server checks a part through its unit (it finds the unit by the `part` line; until then a part file alone reports that it is a part of no unit).
6. Gate: `rux/check_lines.sh` counts each file, so a split file leaves `rux/lines_exceptions.txt` as soon as all its files are within 2000 lines.

Why not (a) or (b): (a) weakens D-N7 for all modules and still does not let the `input` and output regions move; (b) adds trusted code to the verifier and the kernel for a change of layout. (c) changes the front end only, which is untrusted (its output is checked).

## 5. Questions for the user

1. Option (c), part files, as the way to split the twelve files?
2. The word: `part` (recommended), or `include`?
3. May a part hold `const` and types (recommended: yes), or only functions?

## 6. Plan once accepted

- P0, red test first: the SHA-256 part of `rux/aarch64.rux` as `part`, with the bootstrap equal and `check_aarch64` the same. Stop and report if the lowered `.rul` differs.
- P1 to P12: the phases of master plan section 2.2, smallest file first, each with its red test (the file over 2000 lines in `check_lines`) and the full gate list.

## 7. What happened (2026-12-27)

- Part files were built and the twelve files were split with them on branch `claude/master-plan-issues`; every tool stayed the same bytes. The user found the keyword `part` unfamiliar and asked for the Go style (every file of the folder `P/` belongs to `P.rux`, no line to name it). The compiler cannot list a folder: the Rul runtime has no system call for it, and adding one is a new opcode in the frozen v1 set. The user then chose to drop part files and to take independent pieces out as modules. The part files and the split were reverted in one commit (`Revert part files and the split ...`); the twelve files are whole again and listed in `rux/lines_exceptions.txt`.
- An independent piece is a set of functions that reads no region and no `data`, has no `asm` block, and calls only functions of the same set (`tools`: a script reads the call graph of each file). Constants it needs are copied into the module.
- Done: `rux/softf64.rux`, IEEE binary64 arithmetic in integers (fadd, fsub, fmul, fdiv, fcmp, fmin, fmax, fround, fcast, fpack, fshr, fbitlen, fsqrt, fln, fexp, f2i and their 128-bit helpers). tier0 and tier2 held the same twelve functions, and cli held seven of them; cli keeps its own `fdiv`, another algorithm. The module is not proved (its loops have no invariants), so it is not in `stdlib/` (whose modules `rux/check_modules.sh` proves): it is at `rux/softf64.rux`, found through the repository root, which rulc passes as a `--lib` folder. Test: `rux/tests/rux/mod_softf64.rux`.
- Left, because they are small or tied to the constants of their file: what the script still finds is 32 to 396 lines per file (opcode tests that read the `OP_` constants of their file, small helpers). The rest of each file reads or writes the regions and the `data` of the program, so it waits for a way to share state.
- A next candidate that needs no new feature: the `OP_` constants of the Rul opcodes, which `aarch64.rux`, `tier2.rux`, `opt.rux`, `tier0.rux`, `x64.rux`, `asm.rux` and `vfy.rux` each define. A module may export `const` (D-N7), so one module could hold them; every use changes to `MODULE::OP_...`.

