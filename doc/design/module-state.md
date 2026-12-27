# Splitting a file that shares state: design

Status: DECIDED by the user on 2026-12-27 (the three answers of section 5, each as recommended). `part` is BUILT on branch `claude/master-plan-issues` (tests `rux/tests/rux/part_*.rux`), and the twelve files are split (master plan, section 2.5).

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
| (c) part file | the unit names `part DIR.FILE`; the file is more text of the same unit, not a module | the module loader learns a second kind of file; a part has no scope of its own | yes: a part is read at the place of its line, so the program is the same text: same unit, same names, same regions, same obligations |
| (d) no split | the twelve files stay exceptions | none now; the files keep growing | yes |

## 4. Recommendation: (c), part files

A part is text of the unit that names it, kept in another file:

1. A program may write `part DIR.FILE` on a line of its own, between its items. The file `DIR/FILE.rux` is found as a module file is (the folder of the program, then each `--lib` folder), and the rule of C1 holds (no file in the folder of a dependency). Built: only a program has parts; a module or a package with a `part` line is refused, since a module's proof is cached by the list of its files (`rux --units`), which holds no parts.
2. A part holds only `fn`, `const`, `enum`, `struct` and `impl` items; no `cap`, `data`, `region`, `entry`, `export`, `extern`, `use` or `part`. The unit keeps its `data` block, its regions and its `use` lines in its main file, so the place of the state does not move.
3. The items of a part belong to the unit: same qualifier (`cg::sha_init` stays `cg::sha_init`), same regions, same `data`. The compiler reads each part at the place of its `part` line (built this way: the first draft read the parts after the main file, which changes the order of the items whenever a part is not the end of the file). The program is then the same as one file, and the lowered `.rul` differs only in its `# FILE:LINE` comments, which the assembler skips; that is what keeps the bootstrap and the golden outputs. Test: `part_split` and `part_mid` give the same `.rl` bytes as `part_whole` and `part_mid_whole`.
4. A file is the part of one unit only. A second `part` line for it, or a `use` of it, is an error (no copy of code, no second view of the state).
5. Places: the `# FILE:LINE` comments name the part file, so `rulc` and the language server report the error where it is. The language server checks a part through its program: a `.rux` file in the folder above the part that has the line `part DIR.FILE`. `rux --tokens` reads the file alone.
6. Gate: `rux/check_lines.sh` counts each file, so a split file leaves `rux/lines_exceptions.txt` as soon as all its files are within 2000 lines.

Why not (a) or (b): (a) weakens D-N7 for all modules and still does not let the `input` and output regions move; (b) adds trusted code to the verifier and the kernel for a change of layout. (c) changes the front end only, which is untrusted (its output is checked).

## 5. Questions for the user (answered on 2026-12-27)

1. Option (c), part files, as the way to split the twelve files? DECIDED: yes.
2. The word: `part` (recommended), or `include`? DECIDED: `part`.
3. May a part hold `const` and types (recommended: yes), or only functions? DECIDED: yes.

Layout chosen for the split: the parts of `P.rux` are in the folder `P/` beside it (`rux/x64.rux` names `part x64.emit`, the file `rux/x64/emit.rux`); `rux/rux.rux` uses `rx/`, since `rux/rux/` holds library modules. A script that compiles one of the twelve files from another folder passes `--lib` with the folder of the file, so that its parts are found.

## 6. Plan once accepted (done on 2026-12-27)

- P0, red tests first: `rux/tests/rux/part_*.rux`, among them `part_split` and `part_mid`, which must give the `.rl` bytes of the same program in one file.
- P1 to P12: the phases of master plan section 2.2, smallest file first, each with its red commit (the file leaves `rux/lines_exceptions.txt`) and the binary compared with the one built from the whole file. Result: master plan, section 2.5.
