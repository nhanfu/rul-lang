# Rux modules

A module is one source file with the extension `.rux` and no `entry fn main`. A program, or another module, names it with `use`. The compiler (`selfhost/rux.rux`)
reads the file itself; no text is pasted into the program. This file records the decisions, the tests and what is open.

```
use zig.store
use zig.array_list as list { ArrayList }

region xs: ArrayList<i64>

entry fn main() -> i64 {
  list::append(xs, 5)
  return store::get(0)
}
```

## 1. Decisions

Each decision has its reason, the other choice, and one consequence example.

- D-N1. Syntax: `use DIRECTORY.FILE [as NAME] [{ ITEM, ITEM }]` at the top level, anywhere in the file, several on one line if wanted. The path has
  exactly two parts. Reason: `use NAME` (one part) already names a proof certificate of `packages/math`, so the dot tells the two apart, and two
  parts make the internal names unique. Other choice: a new word such as `import`, which is taken by linked functions. Consequence example:
  `use fib_bound` is still a certificate and `use mods.fib_bound` is a module; `use a.b.c` is refused.
- D-N2. Library root: `DIRECTORY/FILE.rux` is looked for in the directory of the program, then in each `--lib=DIR` in the order given. `rulc` adds
  `stdlib` and `selfhost/rux` of its own tree at the end. The first file found is taken. Reason: a program carries its own modules without a flag, and the
  library needs no path in the source. Other choice: only a flag. Consequence example: a program with its own `zig/store.rux` beside it uses that file
  in place of the library's, also for the library modules it loads. A path inside a module is searched in the same way, not from the module's directory.
- D-N3. The qualifier is the file name, or the name after `as`. It belongs to the file that has the `use`. Reason: two modules may have the same file name or
  the same items. Two uses with the same qualifier are refused. Consequence example: `use mods.left` and `use mods.right as other` give `left::value()` and
  `other::value()`; without `as`, `use a.sort` and `use b.sort` in one file are an error.
- D-N4. Items in braces are used without a qualifier. An item can be a name (`ArrayList`) or a prefix (`earr`, for the functions `earr::get`, `earr::set`).
  Nothing comes in unqualified on its own. Reason: a type is written often, and a silent import could change the meaning of a name when the library
  grows. Consequence example: a program that has its own `Point` and writes `use shapes.flat { Point }` is refused (two meanings).
- D-N5. Each file sees only its own items, the modules it uses, and the built-in names. Inside the compiler an item has a name made of the path and the item, such
  as `zig::array_list::push`; an item of the program has `program::`. Entry, export, import, extern, worker, coro, kernel and spec functions of the
  program keep their names. Reason: names of two files cannot meet. Consequence example: a module that writes `low[1]` does not reach the region `low` of
  the program; it is an error. A region of the program may now be called `p` although the library has parameters `p`; with pasted text this was refused.
- D-N6. An item of a file hides a built-in of the same name in that file only. Reason: `ring::len` and `table::drop` are natural names. Consequence example: in
  `ring_buffer.rux`, `len(p)` is the function of the module, and the length of a region cannot be read there with `len`.
- D-N7. A module exports `const`, `enum`, `struct`, `trait` (with its operations) and `fn`. A region is private. An `impl` has no name; it holds for the
  whole program when its module is loaded. Reason: with private regions, only the functions of a module can break its data; an impl belongs to a type and
  not to a file. Consequence example: `store::store_mem[0]` is refused, `store::get(0)` works; `use zig.ord_asc` and `use zig.ord_desc` together are
  refused, as both give `Ord` for `i64`.
- D-N8. The compiler assigns the slots of module regions: the highest number below 64 that no other region has. A module that writes `slot` is refused. A program that uses
  modules writes its own slots as numbers, not as constants. Reason: a module cannot know the slots of the program or of other modules. Other choice: a reserved
  range for each module, which fails at the second library. Consequence example: a program with `slot 63`, and two modules with one region each, get
  63, 62 and 61. The limit of 64 regions counts all files. A slot can change when a module is added, so nothing may depend on its number.
- D-N9. A module is loaded once, and its regions exist once. Reason: two copies would make two stores. Consequence example: if `count_a` and `count_b` both use
  `count`, they add to the same counter (`mod_shared`).
- D-N10. A module holds only `use`, `const`, `region`, `enum`, `struct`, `trait`, `impl` and `fn` (with `pure` and `spec`). `cap`, `entry`, `export`,
  `extern`, `chan`, `data`, certificates and the rest are refused. Reason: capabilities and links are decisions of the program. Consequence example: a
  module that prints makes the program fail until the program declares `cap STDIO`.
  Since D-R3 (rux-refactor.md, section 9) this holds only when the program reaches the function that prints.
- D-N11. Dependencies are loaded depth first and compiled before the files that use them. A missing file and a cycle are errors at the `use`. Reason: each module can
  then be checked before its users. Consequence example: `a` uses `b` and `b` uses `a`: `mods/cycle_b.rux:1:5: modules use each other in a cycle`;
  the shared part must move to a third module.
- D-N12. Each module is checked alone, then linked. `rux --module` compiles a file as a module without a program: it needs no entry, takes all capabilities, and has
  one region of `i64` elements for each generic struct. `rulc` does this for every module (names and types, then the proof kernel) before the program.
  The obligations of the modules are then checked again with the program, and only that second check is what the build without index checks relies on, because
  the size of the shared memory of the generic structs depends on the program. Consequence example: a module with an unguarded index is refused by
  its own name (`the module mods/bad_proof.rux is refused by the proof kernel`). The cost: compiling takes about twice as long
  (`std_big_int` 0.6 s before, 1.3 s now).
  Since D-R1 the program holds only the functions of a module that it reaches; `--module` still gives all of them.
- D-N13. When a module cannot be proved because it uses a statement outside the proof, `rulc` builds with run-time checks, as it does for a program without modules.
  Consequence example: one `loop` in a module takes the proof from the whole program. `check_modules.sh` and `.proved` tests see it.
- D-N14. The library keeps its place: `stdlib/zig/NAME.rux`, used as `zig.NAME`. The test helpers stay in `selfhost/rux/lib` as `lib.trace`,
  `lib.text` and `lib.net`. Reason: the place gives the name in `use`. Consequence example: `use zig.array_list` is the file `stdlib/zig/array_list.rux`.
  The extension of a module was another one before D-N16.
- D-N15. Linking is inside one compilation: the output is one `.rul` text with the existing node kinds. The assembler, the verifier, the backends and the proof kernel are
  unchanged. Constants, records, enums and regions are written `m2_NAME` there (2 is the number of the module, 0 the program), because the
  assembler takes no `::` in them. Error messages show the names and positions of the source. Consequence example: `rul link` and
  `import fn` are not touched and stay the way to link separately compiled files.
- D-N16. `.rux` is the only extension of a source file (decided by the user). A module is a `.rux` file without `entry fn main`; what makes a file a module is a
  `use` that names it, not its name. Reason: one language has one extension, so an editor, a search or a script needs no second rule. Other choice:
  the old extension `.rxi`, which told a script which files are programs. Consequence example: a script that takes every `.rux` file under `stdlib/zig` as a program
  now stops with "no entry"; the check scripts take programs from the top of a directory only, and the modules of the tests are in `tests/rux/mods`.
  A file with an `entry fn` that is named in a `use` is refused by D-N10 (`a module holds only`, and so on, with the word `entry` at the end).
  Seven expected outputs of older tests hold the name of a module file with its extension (`mod_bad_item`, `mod_cycle`, `mod_leak_entry`, `mod_leak_region`,
  `mod_proof_alone`, `mod_slot_number`, `mod_type_in_module`). They were not edited, so these tests fail until the change is approved.
- D-N17. A module that exists only as a `.rxi` file is refused with its own message, and is not read. Reason: "no file for this module" beside a file with that name
  sends the reader to the wrong place; reading it would keep two formats alive. The `.rux` file is looked for in all directories first. Consequence example:
  with only `mods/old_ext.rxi`, `use mods.old_ext` gives ``a module is a `.rux` file, rename the `.rxi` file of this module to `.rux`: `mods.old_ext` ``; with a
  `mods/old_ext.rux` in a later `--lib` directory that file is taken and the `.rxi` file is ignored. The test needs one `.rxi` file, `tests/rux/mods/old_ext.rxi`, the only one left.
- D-N18. `rulc` also looks in the root of its own tree, after `stdlib` and `selfhost/rux`; `check_rux.sh` does the same. A file directly in `stdlib` is then
  `use stdlib.NAME`. Reason: a module name has two parts (D-N1), and a one-part `use NAME` is a proof certificate. Other choices: move the file to a
  directory below `stdlib`, or make `use json_tape` a module when no certificate has that name, which gives one line two meanings. Consequence example:
  `use stdlib.json_tape as json` loads `stdlib/json_tape.rux`; `use stdlib.base64` finds a file too and is refused with `a module holds only ...`, as that file still
  has a `cap` line (section 5).
- D-N19. `stdlib/json_tape.rux` is a module and no longer a program part for `rul link`. Its regions are private, so a program writes the text with
  `json::src_put(i, c)`, calls `json::parse(n)`, and reads strings with `json::out_at(i)`; a key to look for is written with `json::out_put(i, c)`. The names, the results
  and the error numbers of the other functions are the old ones. Outside the range `src_at` and `out_at` give -1. Reason: D-N7 and D-N10 allow
  neither a public region nor `cap`, `export`, `data` and `slot`. Consequence example: `json.src[0] = u8(123)` becomes `json::src_put(0, 123)`; a program that linked the
  old file with `import region json.src` must change to `use`.
- D-N20. The memory of the JSON module is fixed: 524288 bytes of text, 524288 bytes of output, 524424 words of nodes. Reason: the proof kernel accepts every index of a fixed array
  behind a guard, and the text limit is the one `parse` always had. The nodes cannot run out: a node takes at least two bytes
  of text (its own and a separator), except for at most 64 open brackets and the last node, so 262208 nodes are enough. Other choice: regions that grow, as before.
  Consequence example: a text of 524289 bytes gives -1, as before, and the caller must read a larger file in parts (section 6).
- D-N21. The loops of the module have no `continue` and the parser is one function for each step. Reason: the proof does not support `continue` (D-N13), and one such statement
  takes the proof from every program that uses the module. Consequence example: `rulc` checks the module alone with the proof kernel (60 facts), so a wrong index in it stops
  the compilation. A program that reads a `data` text by index, as `json_import_basic` does, is itself outside the proof and is built with run-time checks. The new code was compared with
  the old one on 6000 random texts, two thirds of them damaged: the same nodes, strings, numbers and error numbers.

## 2. How it works

`mod_load` reads a file, `lex` splits it into its own range of tokens, `mod_scan` lists its items and uses. When all files are read, `mod_names` gives every name that
means an item its full name; the original spelling is kept for messages. A field name, a member of an enum, a word after `@` or `.`, and the words of a region
declaration are not names of items. `parse_all` then parses the files in the order of D-N11, and `mod_slots` assigns the slots. The position of a token
holds the number of its file. A program without `use DIRECTORY.FILE` skips all this.

Options of `rux`: `--lib=DIR` (may be repeated), `--module`, `--units` (lists the modules of a program and their files, dependencies first).

## 3. Limits

- 128 modules, 1024 uses, 4096 names in braces, 16384 items in one program. The other limits of a program (64 regions, 8 generic structs, 16
  regions of them, 16 records) count all files together.
- A string that names a constant (`r[i + "NAME"]`, the old form in the compiler sources) follows the rules for names (D-R7 in rux-refactor.md). A name that is not found
  is reported by the assembler and not by `rux`.
- `rulc` replaces the slot number in a verifier message by the region name only for regions of the program.

## 4. Tests

`selfhost/tests/rux/mod_*` with the modules in `tests/rux/mods`. The first five were red before the change:

| Test | Shows | Before |
|---|---|---|
| `mod_use_basic` | a function of a module, exit code 42 | unknown function `arith::double` |
| `mod_qualified_two` | the same names in two modules and the program | `as` is not a declaration |
| `mod_missing` | a missing module is refused | the program was accepted |
| `mod_cycle` | a cycle is refused | unknown function, not the cycle |
| `mod_region_slot` | equal region names, slots 0 and 63 in the program | unknown function `cells_a::put` |

For D-N16 and D-N17: `mod_ext_rux` (red before: no file for this module) and `mod_ext_rxi_refused` (red before: the program was accepted).

For D-N18 and D-N19: `json_import_basic` (red before: no file for this module `stdlib.json_tape`).

Added with the implementation: `mod_items` (records, enums, structs, traits, constants), `mod_const`, `mod_shared`, `mod_requires`, `mod_proof_alone`,
and the refusals `mod_private_region`, `mod_no_item`, `mod_slot_number`, `mod_leak_region`, `mod_leak_entry`, `mod_bad_item`, `mod_two_names`,
`mod_owner`, `mod_bad_path`, `mod_type_in_module`.

`selfhost/check_modules.sh` checks every library module alone, with the proof kernel: 53 since `json_tape` is one (52 before).

The `.pre` lists are gone. In the `std_err_*` tests the uses are on line 2, which was empty, so the line numbers of the expected errors did not change.
`net_epoll` has a golden `.rul` text with plain constant names, so its constants are now written in the test itself; `mod_const` uses `lib.net`.

## 5. Open

- A module is a source file: there is no compiled form, so each program compiles its modules again.
- `worker`, `coro`, `extern`, `data` and `chan` in a module; a private function (every `fn` of a module can be called).
- The other files directly in `stdlib` (`base64`, `vec`, ...) are linked modules of the older kind (`cap`, `export fn`, `slot`) and were not changed; only `json_tape` is a module.
- The compiler itself is still one file, `selfhost/rux.rux`. The seed has modules now (D-R9 in rux-refactor.md), so it can use the library.
