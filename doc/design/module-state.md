# Splitting a file that shares state: design

Status: option (c), part files, was accepted, built and then DROPPED by the user on 2026-12-27 (section 7). The way taken now: take the independent pieces of the long files out as real modules (D-N7, D-N8, D-N10 unchanged), one at a time. A piece that shares state moves with region parameters (section 9, accepted by the user on 2026-12-27): the program keeps its regions and gives them to the functions of the module at each call. Sections 1 to 6 are kept as the record of the choice.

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
- An independent piece is a set of functions that reads no region and no `data`, has no `asm` block, and calls only functions of the same set (found from the call graph of each file). Constants it needs are copied into the module.
- Done: `rux/softf64.rux`, IEEE binary64 arithmetic in integers (fadd, fsub, fmul, fdiv, fcmp, fmin, fmax, fround, fcast, fpack, fshr, fbitlen, fsqrt, fln, fexp, f2i and their 128-bit helpers). tier0 and tier2 held the same twelve functions, and cli held seven of them; cli keeps its own `fdiv`, another algorithm. The module is not proved (its loops have no invariants), so it is not in `stdlib/` (whose modules `rux/check_modules.sh` proves): it is at `rux/softf64.rux`, found through the repository root, which rulc passes as a `--lib` folder. Test: `rux/tests/rux/mod_softf64.rux`.
- Left, because they are small or tied to the constants of their file: what the call graph still shows is 32 to 396 lines per file (opcode tests that read the `OP_` constants of their file, small helpers). The rest of each file reads or writes the regions and the `data` of the program, so it waits for a way to share state.
- Done: `stdlib/rul/opcode.rux`, the opcode numbers that `aarch64.rux`, `tier2.rux`, `opt.rux`, `tier0.rux`, `x64.rux`, `asm.rux` and `vfy.rux` each defined as `OP_` constants (106 names, the same values everywhere). They are `opcode::NAME` now, and `"OP_X"` used as a constant by its name is `"opcode::X"`. A module of constants is proved by `check_modules`, so it is in `stdlib/`. Every tool is the same bytes as before. Test: `rux/tests/rux/mod_opcode.rux`.

## 8. Splitting at the boundary between two stages (2026-12-27)

Asked by the user: take a stage that builds state and is followed by a stage that only reads it (lex, parse, lower in `rux.rux`; decode, then code generation or execution in the backends and the interpreters) out as a module, with the state handed over whole, by return or by channel, without a new opcode.

What the language allows today, tried on small programs:
- A region cannot be a parameter or a result of a function (section 2.4: `expected slot`), and the regions of a module are private (D-N7), so neither side can name the other's region. A module holds no `chan` (D-N10), so a channel cannot cross the boundary either.
- A region of a generic struct owned by the program can be passed by reference to a function of a module (D-D65), and the module can fill it: `region toks: Toks<i64>` with a field `kind: [i64; 65536]`, filled by `lexer::scan(toks, 1000)` in a module, works.
- But an array field has at most 65536 elements (D-D48), and a region of records has a fixed `len` when it has such fields (D-D50): no `grow`. The tables of the tools are larger and grow: `r_toks`, the node tables and the output buffers have up to 8 million cells (`r_fwd` of aarch64.rux, max 8388608) or 64 MiB to 256 MiB of bytes (`r_out`, `r_image`). A non-generic struct as the type of a region is refused too (`region toks: Toks` gives `expected slot`).

So no stage of the twelve files can be taken out today without a change of the language. Every stage reads or writes at least one table above these limits: the input image and the output buffer of each backend, the token, node and output tables of `rux.rux`, the node tables of `vfy.rux`, `tier0.rux`, `tier2.rux`, `opt.rux`, `link.rux` and `decompile.rux`.

The smallest change that would allow it, with no new opcode and no change to the trusted parts (vfy, the backends, the kernel): a region parameter of a module function that the front end specializes. `fn scan(r: region i64, n: i64)` in a module; a call `lexer::scan(r_toks, n)` in the program makes, inside `rux`, a copy of `scan` whose accesses to `r` are accesses to the slot of `r_toks`, once for each region passed. The Rul program that comes out is the one that would be written by hand today, so vfy and the kernel see nothing new; the module still owns no region of the program and cannot name one that it is not given. The other change, lifting the limit of 65536 elements and allowing `grow` for records with array fields, touches the layout rules D-D48 to D-D50 and is larger.

This needs the user's decision and its own design document before any of the twelve files is split at a stage boundary.


## 9. Region parameters (accepted 2026-12-27)

The user accepted the change of section 8: a function takes a region as a parameter, and the front end makes one copy of the function for each set of regions it is called with. Like a template of C++ or a generic of Rust, only the code is copied; no data is copied and the module is not copied. Decisions:

- D-N23. A parameter `NAME: region T` is a region parameter. T is the element type, written as the type of a region (`i64`, `u8`, `f64`, `i32` ..). Example: `fn scan(src: region u8, toks: region i64, len: i64) -> i64`. The other parameters are the value parameters, at most 4 as before; region parameters do not count, and a function has at most 8 of them.
- D-N24. A function with region parameters is a plain `fn`: not `entry`, `export`, `extern`, a worker, a coroutine, `pure`, `spec`, with a type parameter, a record parameter, an `effects` clause, `@depth` or a `-> never` result. Reason: each of these gives the function one fixed shape in the output (a symbol, a table entry, a fixed effect on slots, one recursion count) that a set of copies cannot have. Message: "a function with region parameters is a plain fn ..". A program and a module may both declare one.
- D-N25. At a call the argument of a region parameter is the name of a region that the caller sees: one of its own regions, or one of its own region parameters. It is not an expression. Messages: "this parameter takes a region, give the name of a region here" (a number, a variable, an expression, a data block), "the region has another element type than this region parameter" (`r_toks: i64` given to `src: region u8`), and "this region cannot be a region parameter" for a region of records or of a struct and a union region, whose cells are reached through fields.
- D-N26. Copies. Before lowering, the front end walks the calls of every function. A call of `f` with the regions (r1, .., rk) makes the copy of `f` for that tuple, once; the body of a copy is walked in turn, so a region parameter passed on to another function gives that function's copy for the real region. Copies are named `NAME/1`, `NAME/2` .. in the order they are found (`lexer::scan/1`); `/` is not a character of a Rux name, so no copy can clash with a function. In the body of a copy a region parameter IS the region given: `src[i]` is `RegionLoad u8x1 <slot of r_src> i`, written as the hand-written function would be. So there is no new opcode and no change to `asm`, `vfy`, the backends or the kernel. A function that is never called has no copy and is not lowered (its body is checked in each copy, as in C++).
- D-N27. Privacy (D-N7 unchanged). A module function reaches only the regions it is given; a name in module code still never names a region of the program, and the program never names a region of the module. A module may give its own private region to its own function with a region parameter.
- D-N28. In the body a region parameter is used as a region: index read and store, `len`, `grow`, the built-ins that take a region, and passed on to a region parameter. It is not a value: `let x = src` stops with "this expression has no value", and passing it to a value parameter stops with "a region cannot be passed to a function", the messages of today.
- D-N29. A contract (`requires`, `ensures`) does not name a region parameter. Reason: the call site proves a `requires` with the arguments put in its place, and a region is not such an argument. Message: "a contract cannot name a region parameter". A value contract (`requires n <= 4096`) is fine.
- D-N30. Checks and proof: each copy is checked and its obligations are written against the real region, its `min` and `max` (rux-types A1, A3). A copy that indexes `src[i]` proves `i < len(src)` (or a bound below the region's `min`) as any function does; `len(src)` is the length of the real region. Each copy is one more function in the output, with its own `func_sig` and `func_region_effect` lines, its own id and its own obligations.
- D-N32. The effect of a copy. Each copy gets its own `func_region_effect` line: the slots of the regions its body names (its region parameters, given their real regions, and the regions of its module), and the effects of the functions it calls (copies, and functions without region parameters by their `effects` clause, or every region without one), computed to a fixed point. vfy checks that line as for any function: the body may touch only those slots, and a caller must hold every slot of its callee. Reason: a caller with an `effects` clause (most functions of the backends have one) may only call a function whose effect is within its own; a copy with the default effect (every region) could not be called from it. A function with region parameters still has no `effects` clause of its own (D-N24), since its slots are not known until it is called.
- D-N31. Limits: 8 region parameters in a function, 512 copies in a program. A function that calls a copy of itself for another tuple is recursion and needs `DIVERGE`, as any call to itself.

Implementation: `rx::rp_*` in `rux/rux.rux`. The region parameters of a function are kept apart from its value parameters (`OB_RPL`, `OB_RPN`), so the value parameters, `FN_NPARAM` and `FN_PTYPES` of a copy are those of a function without them. `rx::rp_scan_all` finds the copies before lowering; `lower_all` lowers each copy at the place of its function (the order keeps every callee before its caller); `region_named` gives the region of a region parameter while a copy is lowered; `put_fn_table` writes one table entry for each copy, and `fn_dense` counts a function with copies once for each copy.

Tests, red first: `rux/tests/rux/rp_*.rux` with the modules `rux/tests/rux/mods/rp_lex.rux` and `rp_peek.rux`: a module that fills a region of the program (`rp_fill`), two copies of one function (`rp_two`), a region parameter passed on (`rp_pass`), a function of the program with one (`rp_local`), the names of the copies (`rp_names`); `rp_fill`, `rp_two` and `rp_pass` are also proved by the kernel. The refusals: a value given (`rp_not_region`), another element type (`rp_type`), the parameter used as a value (`rp_store`), given to a value parameter (`rp_to_value`), a kind of function that cannot have one (`rp_kind`), a contract that names one (`rp_contract`), and a module that names a region of the program (`rp_private`, refused before this change too).

## 10. Splits with region parameters (2026-12-27)

A function moves to a module when it reads no `data` and has no `asm` block, and every function it calls moves too (the check of `movable`, below). It takes as region parameters the regions of the program that it, or a function it calls, reads or writes, in the order the program declares them; the names stay the same, so its body does not change. A call gives the regions first: `t2::nt(i, 1)` becomes `base::nt(r_nodes, i, 1)`. A constant the module needs is copied into it, or named from the module that already has it (`softf64::F64_POS_INF`); a constant that only moved code used leaves the program.

What can move, counted on the twelve files (functions that read no `data`, closed under calls): tier2 1856 of 2593 lines, wasm 1685 of 3095, aarch64 1009 of 2907, opt 1815 of 3963, decompile 1921 of 4896, tier0 850 of 3548, link 785 of 4410, x64 3342 of 7921, asm 2035 of 8458, vfy 1759 of 11450, cli 2485 of 14691, rux 5123 of 37390. So region parameters bring tier2, wasm and aarch64 under 2000 lines. The other nine keep most of their code in functions that print messages from the `data` block of the program, which a module cannot have (D-N10); they need a second change (data of a module, or data given like a region) before they can go under 2000 lines.

- tier2 (2593 -> 686 lines): five modules in `rux/tier2/t2/`, one for each stage: `base` (reads of the image and the data file, node table, globals, opcode classes), `wide` (128-bit helpers and Fma), `plan` (stage 3, the tile plan), `tiles` (stage 4, the tile loop) and `whole` (the whole-column route). The Rul that rux writes is the same code with other function names (`t2::base::nt/1` for `program::t2::nt`) and the F64 constants taken from `softf64`; the summary of vfy has the same 7578 nodes. check_tier2: 45 same, zone vs plain 45 same (the switch of the tile skip is now in `t2/tiles.rux`). `rux/check_summary.sh` now lowers a source in its own directory, where its modules are.
- wasm (3095 -> 1335 lines): `rux/wasm/w/enc.rux` (reading the image, the bytes and LEB128 numbers of the module, the block stack and the checks written into the code), `rux/wasm/w/rt.rux` (the WASI calls and the regions in linear memory, one module because they call each other) and `rux/wasm/w/defs.rux` (the global slots that the program and both modules name, `defs::G_MODLEN`). Same Rul code with other function names; three functions that nothing called (`ldi32`, `ldi64`, `st64`) are no longer written, since an unreached function of a module is left out. check_wasm: 50 same; check_depth 27; the cost targets of wasm the same. `check_wasm.sh` lowers wasm.rux in its own directory.
- aarch64 (2907 -> 1737 lines): `rux/a64/img.rux` (the reads of the image, the function table, the region declarations), `rux/a64/enc.rux` (the bytes of the output, patches, the block stack and one function per instruction form), `rux/a64/gen.rux` (division, exit, branches, calls, SHA-256, the columns and the NEON Ln and Exp, the start) and `rux/a64/defs.rux` (shared global slots, registers and constants). `TARGET_DARWIN` stays in `aarch64.rux`, so the macOS build is still one `sed` on that file. A moved function that had an `effects` clause loses it and takes the effect of D-N32; one without region parameters keeps `effects(none)`. A constant of another module named in the string form (`"opcode::DIV"`) is written as a plain name in a module, where rux does not resolve the string form. Checked: the new backend writes byte for byte the same executable as the old one for 83 programs (rux/tests/x64, m4-a64 and the tier2 programs), for Linux and for macOS (166 of 166 the same, same stderr and exit code); check_aarch64 and check_macos structure ok (execution PENDING-CI as before); the cost targets of aarch64 the same. The scripts that lower `aarch64.rux` from stdin pass `--lib=rux` so that `use a64.FILE` is found.
