# Splitting a file that shares state: design

Status: PLANNED. A proposal, written after the user's decision of 2026-12-27 (master plan, section 2.4: an exception for the twelve long files now, and a design for a way to share state). No code. The recommendation of section 4 waits for the user's answer to the questions of section 5.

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
