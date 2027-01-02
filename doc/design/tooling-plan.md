# Plan: editor support for Rux and Rul

## Decisions taken (the user delegated them to the lead)

| # | Decision |
|---|---|
| T1 | VS Code first |
| T2 | The highlight grammar is generated from one keyword list, taken from the compiler sources. A check fails when they differ |
| T3 | The files are in `tools/editors/` at the root of the repository |
| T4 | The language server is Python and calls `ruxc` and `rux`, as section 4 says |
| T5 | Packages from npm are allowed only with exact versions, for the VS Code extension and its tests |
| T6 | A program that is not proved is an error, as in `ruxc` |
| T7 | No formatter yet |
| T8 | The extension is not published. Its license is the one decision still open for the user, and the work does not depend on it |

Status: E0 to E5 are built (E3 hover, E4 go to definition and E5 completion on 2027-01-02, gates `check_editor.sh definition` and `completion`, code `lsp/index.py`, `lsp/complete.py`); E6 is built on branch `claude/master-plan-w3` (2027-01-02, gates `check_editor.sh treesitter` and `neovim`); E7 is not. Section 10 says where the result differs from the plan. Written 2026-12-26 on branch `rux-primitives`; the facts about the repository were read at heads `5a07c9b1` and `1b7caef9`
(the second only adds sorting examples and their gate). Line numbers are those of these heads and will move; the name of the function or constant is given with each.

## 0. Summary and reading guide

Rux (`.rux`) is the readable source language. Rul (`.rul`) is the assembly text that Rux lowers to, and `.rl` is its binary form, which no editor needs to open.
Today an editor shows both languages as plain text, and errors are read in a terminal. After this plan:

| Order | What the user gets | Phase |
|---|---|---|
| 1 | Colors for `.rux` and `.rul` in VS Code | E1 |
| 2 | Errors of `ruxc` under the right word when a file is saved, with the `help` line of the proof kernel | E2 |
| 3 | The signature and the contract of a function when the pointer is on its name | E3 |
| 4 | Jump to the definition, also into a module named by `use` | E4 |
| 5 | Completion of names, fields and `imath::` functions | E5 |
| 6 | Colors in Neovim, Helix and Zed, and the same language server there | E6 |
| 7 | A formatter, only if the user asks for one | E7 |

The five choices that shape the rest:

- The word lists come from the compiler sources by a generator, so a new keyword cannot be missing from the grammar without a red test (section 3.2).
- The TextMate grammar is primary, because the first editor is VS Code. tree-sitter follows in E6 (section 3.1).
- `rux --tokens` already prints the tokens of a file. It is the reference for every highlighting test (section 3.4).
- The language server is a small Python program that starts `ruxc` and `rux` as they are. The compiler does not change (section 4.1).
- Diagnostics run on save, not on each key. `ruxc` on `examples/employee` takes about 1 second (section 4.3).

How to read it:

| Reader | Sections |
|---|---|
| The user, to decide | 0, then 8 |
| An agent that builds a phase | 7 first, then the phase in 6, then the parts of 2 to 4 that the phase names |
| Anyone who doubts a claim | 1 and 2 for sources, 9 for what was not checked |

## 1. Current state, measured

### 1.1 Editor support in the repository

None was found. What was searched, over the files that git tracks:

| Search | Result |
|---|---|
| File names with `tmlanguage`, `tree-sitter`, `vscode`, `lsp`, `highlight`, `vim`, `emacs`, `grammar`, `sublime`, `pygments`, `textmate`, `language-config`, `package.json`, or ending in `.scm` | no file |
| File contents with `tmLanguage`, `tree-sitter`, `vscode`, `language server`, `LSP`, `syntax highlight`, `neovim`, `textmate` | one file, `rux/opt/opt.rux`: its constant `G_LSP` is a stack pointer of the optimizer, not a language server |
| Commit messages of all branches with `highlight`, `vscode`, `tree-sitter`, `lsp` | one commit, `7d5e005b`; its subject is about proof rules, not editors |
| File names with `fmt` or `formatter`; the words `"fmt"` and `"format"` in `rux/cli.rux` | none, so there is no formatter either |

### 1.2 What exists and can be reused

| Tool | What it gives | Source |
|---|---|---|
| `rux NAME --tokens < FILE` | every token as `KIND LINE:COLUMN TEXT`; comments are not printed | `rux/rux.rux`, option `K_S551` (1695), kinds `T_*` (769 to 822) |
| `rux NAME --ast < FILE` | the program as a tree in text; no positions and no contracts, so it cannot serve hover | `rux/rux.rux`, `K_S550` (1694) |
| `rux NAME --units --lib=DIR` | each module and the path of its file, dependencies first | `doc/design/rux-modules.md` section 2 |
| `rux NAME --module [--oblig]` | checks one library module without a program | `doc/design/rux-modules.md` D-N12, used in `rux/check_modules.sh` |
| `ruxc FILE OUT` | the full check and the build | `rux/bootstrap.sh`, the text after `cat > "$O/ruxc"` (49) |
| `oblig` | the proof kernel: errors with place, reason and help | `rux/proof/oblig.rux` |
| `rul check --json FILE.rul` | one JSON diagnostic for a Rul file | `rux/cli.rux` |
| `asm --lines < FILE.rul` | the source line of each node, one number on each line | `rux/asm.rux`, `K_LINESARG` (288) |

### 1.3 Size of the material

| Item | Count |
|---|---|
| `.rux` files tracked by git | 2,149 at `5a07c9b1`, 2,153 at `1b7caef9` |
| `.rul` files tracked by git | 1,010 |
| `rux/rux.rux`, the largest source | 34,912 lines |

### 1.4 Programs on the machine of this plan

Present: Python 3.14.4, Node 22.22.1 with npm, VS Code 1.140.0, Neovim 0.11.6, Vim. Not present: the `tree-sitter` command, Helix, Zed, Cargo, and the Python packages `pygls` and
`tree_sitter`. JetBrains editors were not looked for.

## 2. Language facts the tools need

All line numbers in 2.1 to 2.6 are in `rux/rux.rux`, and those in 2.7 are in `rux/asm.rux`, unless another file is named.

### 2.1 Rux tokens

| Token | Rule | Source |
|---|---|---|
| Blank | space, tab, return, newline | `rx::step` (2605) |
| Comment | `#` to the end of the line. There is no block comment | `rx::step` |
| Identifier | a letter or `_`, then letters, digits, `_`; a `.` or `::` continues it when a letter or `_` follows. ASCII only | `rx::step`, `rx::isidst`, `rx::isidc` |
| Loop label | `'` and then a letter or `_`, then letters, digits, `_` | `rx::step`, `rx::is_label` |
| Integer | decimal digits, or `0x` or `0X` and hex digits. No `_`, no suffix, no sign | `rx::lex_num` (2461) |
| Float | digits, `.`, digits, then an optional exponent `e` or `E` with an optional sign | `rx::lex_num` |
| String | `"` to `"`; `\` protects the next byte. A newline inside is an error | `rx::lex_str` (2518) |
| Operators | the table in 2.2 | `rx::lex_punct` (2543), `K_PUNCT` (2194) |

Consequences that a grammar must get right. Each was tried with `rux --tokens`:

- `mods.arith`, `rx::fail` and `a::b.c` are one token each. A field path such as `cache.name` is one token too, so the lexer does not separate the name and the field.
- `a :: b` with blanks is three tokens.
- `1e5` is the integer `1` and the name `e5`. `1.5e3` is a float. `1_000` is `1` and the name `_000`.
- `>>s` is one operator only when no identifier character follows; `>>sx` is `>>` and `sx`. The same holds for `<u` and `>u`.
- `é` in a name is refused with `unexpected character`; in a comment or a string it is allowed.
- A `\` at the end of a line inside a string also protects the newline, so such a string goes over two lines. A TextMate grammar works line by line and must use a begin/end rule for strings.

The column of a token is a byte offset plus 1 (`rx::tok`, 2444). In the line `"é" x` the `x` is reported at column 6 and not 5. Section 4.2 needs this.

String escapes are decoded by the assembler, not by `rux`: `\\`, `\"`, `\n`, `\r`, `\t`, `\0` and `\xHH` (`as::esc_val` in `rux/asm.rux`, 6780). Any other escape is an error there.

### 2.2 Rux operators

From `K_PUNCT` (2194) and the special cases in `rx::lex_punct`; the levels are those of `rx::bprec` (3601), a higher number binds tighter.

| Level | Operators |
|---|---|
| 1 | `\|\|` |
| 2 | `&&` |
| 3 | `==` `!=` `<` `>` `<=` `>=` `<u` `>u` |
| 4, 5, 6 | `\|`, `^`, `&` |
| 7 | `<<` `>>` `>>s` |
| 8 | `+` `-` |
| above 8 | `*` `/` `%` |
| one operand | `-` `!` |
| assignment | `=` `+=` `-=` `*=` `/=` `%=` `&=` `\|=` `^=` `<<=` `>>=` |
| other | `->` `=>` `..` `::` `:` `,` `;` `.` `@` and the three pairs of brackets |

`&&` and `||` evaluate both sides (`doc/design/cost-clauses.md`, section 3, "Steps"). A hover text on them could say so; this plan does not include it.

### 2.3 Rux words

Rux has no reserved words. The lexer gives every word the kind `T_IDENT`, and the parser compares its text where it expects a keyword. So `let cost = 1`, `let result = 1` and
`let requires = 1` are accepted (tried). A grammar must therefore color many words only in their context.

Words that the grammar colors everywhere:

| Group | Words | Source |
|---|---|---|
| Statements | `let` `var` `if` `else` `while` `loop` `break` `continue` `return` `switch` `lease` | `rx::parse_stmt` (4128), `K_S48` to `K_S59` |
| Types | `i64` `u8` `f64` `bool` `i8` `i16` `i32` `u16` `u32` `u64` `usize` `isize` `f32` `Io` `Future` `ConcFuture` `Group` `Fin` | `rx::parse_type` (2884), `K_S24` to `K_S27`, `K_SZ_I8` to `K_SZ_F32`, `K_S577` to `K_S579`, `K_S615`, `K_FIN` |

Words that the grammar colors only in the place shown:

| Words | Place | Source |
|---|---|---|
| `fn` `const` `arena` `enum` `data` `fntable` `arena` `chan` `module` `cap` `use` `struct` `trait` `impl` `lemma` `extern` `entry` `export` `import` `default` | start of an item | `rx::parse_item` (6887) |
| `pure` `spec` `kernel` `pipeline` `worker` `coro` | directly before `fn` | `rx::parse_item` |
| `opaque` `unique` | before `struct` | `rx::ow_head` (33606) |
| `own` | before a parameter name | `rx::ow_own` (33629) |
| `requires` `ensures` `cost` `effects` `moves` `use` | function header, after the result type | `rx::parse_fn` (6453) |
| `noreturn` | after `->` | `rx::parse_fn`, `K_NR_WORD` |
| `invariant` `iterations` | loop header, after `@bound(N)` | `rx::parse_inv` (4059), `rx::it_parse` (4067) |
| `forall` `in` | contract, `forall i in 0..N: E` | `rx::parse_forall` (3662) |
| `result` | contract | `K_RESULT` (1928) |
| `slot` `len` `min` `max` `input` `output` | region declaration | `rx::parse_region` (6107) |
| `for` | `impl TRAIT for TYPE` | `rx::parse_impl` (32364) |
| `as` | after `use DIRECTORY.FILE` | `rx::mod_adduse` (7470) |
| `ro` `mut` `nul` `bytes` `void` `worker_safe` | `extern` declaration | `rx::parse_extern` (14240) |

Capability names, upper case, after `cap`: `NONE` `NET_RING` `STORAGE_DMA` `GPU_DISPATCH` `DIVERGE` `FS_READ` `FS_WRITE` `NET` `CLOCK` `STDIO` `TASK` `FFI`, joined by `|`, or `auto`, or
an integer (`rx::parse_cap` 6045, `rx::capval` 2692).

Attributes after `@`:

| Attribute | Place | Source |
|---|---|---|
| `@bound(N)` | loop header; index, `r[i] @bound(N)` | `rx::parse_bound` (3944), `rx::parse_unary` (3814) |
| `@depth(N)`, N from 1 to 4096 | function header | `rx::parse_fn`, `K_DEPTH_W` |
| `@sig(TYPE)` | `if` that gives a value | `rx::parse_ifv` (22125) |
| `@c_export(...)` `@loose` `@fg(N)` `@pol(X)` | function header | `rx::parse_fn` |
| `@fg` `@pol` `@tok` `@proof` | after a call | `rx::is_node_attr` |

Refused forms: `asm { }`, `declare`, `@hdr`, `@label`, `@raw`, `@id`, `@slot`, and `record` in place of `struct` (`K_LEAK_*` 1001 to 1006, `K_ST_REC` 1070). The grammar does not color them,
so an old form does not look valid.

Built-in functions, by the constants that hold their names:

| Group | Names | Constants |
|---|---|---|
| System calls and region operations | `sys_*`, `len`, `grow`, `free`, `new`, `drop`, `move` | first words of the table `K_S265` (1412); `K_S451` to `K_S463`; `K_S277` to `K_S279` |
| Numbers | `sqrt` `floor` `ceil` `abs` `ln` `exp` `fma`, `wrapping_*`, `truncate_*` | `K_S312` to `K_S318`, `K_SZ_W*`, `K_TR_*` |
| Channels, tasks, asynchronous work | `send` `recv` `try_send` `try_recv` `recv_val` `close` `bind_eventfd` `spawn` `join` `task_self` `cpu_count`, `io_*`, `group_*`, `queue_*`, `coro_resume` | `K_S188` to `K_S194`, `K_S211` to `K_S214`, `K_S580` to `K_S649` |
| Columns | `col` `store_col` `sum` `max_of` `min_of` `select` `slice` `gather` `compact` `ring_enqueue` `assert_finite` | `K_S370` to `K_S380` |
| Layout | `size_of` `byte_at` | `K_GN_SZOF`, `K_GN_BYAT` |
| Contract only | `imath::min` `imath::max` `imath::ilog2` `imath::pow2` | `K_GH_MIN` to `K_GH_POW` (1708 to 1711) |
| Named numbers | `O_RDONLY`, `CLOCK_MONOTONIC`, `STDERR` and others | first words of the table `K_S515` (1659) |

An item of a file hides a built-in with the same name in that file (`doc/design/rux-modules.md`, D-N6). A grammar cannot see this; the language server can.

### 2.4 Rux forms with a meaning for the tools

| Form | Shape | Source |
|---|---|---|
| Capability | `cap STDIO\|FS_READ` | `rx::parse_cap` (6045) |
| Module | `use zig.array_list as list { ArrayList }`, exactly two parts in the path | `rx::mod_adduse` (7470); `rux-modules.md` D-N1 |
| Proof certificate | `use fib_bound`, one part, no dot | `rx::parse_usefile` (8498) |
| Lemma in a header | `use NAME(E)` between `)` and `{` | `rx::parse_fn` |
| Region | `arena R: i64 slot 2 len 256`, or `min A max B`, or `arena R: [i64; 4]` | `rx::parse_region` (6107), `rx::parse_array` (6301) |
| Contracts | `requires E`, `ensures E`, one `cost E` | `rx::parse_contract` (6440), `rx::parse_fn` |
| Loop | `while C @bound(N) iterations k <= E invariant E {`; the same after `loop` | `rx::parse_stmt` (4128) |
| Loop label | `'outer: while ...`, then `break 'outer` or `continue 'outer if C` | `rx::parse_stmt` |
| Value `if` | `if C @sig(i64) { A } else { B }` | `rx::parse_ifv` (22125) |
| Vector code | `kernel fn NAME(n: i64) -> f64 { ... }` | `rx::parse_item`; example `rux/tests/rux/kernel_mask8.rux` |
| Task body | `worker fn NAME() -> i64 { ... }` | `rx::parse_item`; example `rux/tests/rux/cancel_threaded.rux` |
| Foreign function | `extern "LIBRARY" fn NAME(ro, bytes(0), i64) -> i64 worker_safe`; the parameters are kinds without names | `rx::parse_extern` (14240) |
| Constant in a string | `r[i + "NAME"]`, an old form in the compiler sources | `rux-modules.md` section 3 |

### 2.5 What a `.rux` file can be

`ruxc` refuses a library module, because it looks for an entry: on `stdlib/zig/array_list.rux` it prints ``1:1: the program has no `entry fn` ``. The server must therefore know the kind of a file.

| Kind | How to recognize it | Example |
|---|---|---|
| Program | the tokens `entry` `fn` occur in it | `examples/employee/employee.rux` |
| Module | no entry, and none of `cap`, `export`, `import`, `extern`, `chan`, `data` starts an item | `stdlib/zig/array_list.rux` |
| Link module | no entry, but one of those words starts an item | `stdlib/base64.rux`, `stdlib/vec.rux` |

`rux --module` refuses a link module (`a module holds only ...`), while plain `rux` accepts it. Both were tried on `stdlib/base64.rux`, `stdlib/vec.rux` and `stdlib/str_buf.rux`.

### 2.6 Rux module rules for definition and completion

From `doc/design/rux-modules.md`:

- A path `D.F` is the file `D/F.rux`, looked for in the directory of the program and then in each `--lib` directory in order. `ruxc` adds `stdlib`, `rux/rux` and the root of its own tree
  (D-N2, D-N18). A path inside a module is searched in the same way, not from the directory of the module.
- The qualifier is `F`, or the name after `as`, and is valid only in the file with the `use` (D-N3).
- A name in braces is used without a qualifier. It can be an item, or a prefix: `earr` stands for `earr::get` and `earr::set` (D-N4).
- A module exports `const`, `enum`, `struct`, `trait` and `fn`. A region is private (D-N7).
- A function name can contain `::` itself, for example `rx::fail` in `rux/rux.rux`. So the part before `::` is not always a module.

### 2.7 Rul text

Rul is read line by line, and words are separated by blanks.

| Item | Rule | Source |
|---|---|---|
| Comment | `#` outside a quoted string, to the end of the line | `as::next_line` (1278) |
| Blank | also the Unicode blanks, for example U+00A0 | `as::wsl` (907) |
| Directive, the first word | `const` `record` `default` `local` `cap` `arena` `data` `const_data` `link_meta` `export` `import` `ffi_meta` `ffi` `export_meta` `c_export` `br_table` `call_table` `chan` `proof` `func_region_effect` `node` `output` | `K_WORDS` (412), list `NS_DIR` = 15 |
| Node with a name | `$n = Add $a 1`, or `node $n = Add i64x1 a=$a b=1` | the main loop (from 7930), `as::assigned` (7884) |
| Node without a name | `_ = RegionGrow 1 1`, or a line that starts with an opcode: `If $full`, `End 0` | the main loop |
| Local slot | `%0` to `%63`, or an alias from `local %x = N` | `as::local_slot` (2294) |
| Opcodes, 107 | upper case first: `Add`, `RegionLoad`, ... | `K_WORDS`, list 7; also `rux/asm/opcodes.txt` |
| Lanes | `i64x1`, `f64x8`, `maskx4`, `u8x1`, ... | `K_WORDS`, list 8 |
| Proof rules | `func_sig`, `region_decl`, `loop_bound`, ... | `K_WORDS`, list 9 |
| Capabilities | `FS_READ`, `fs_read`, `CAP_FS_READ`, or a mask such as `0x8` | `K_WORDS`, list 10 |
| Attributes | `key=value`, keys `fg` `pol` `proof` `tok` `const` `const_i64` `a` `b` `c` `d` `table` `idx` | `K_WORDS`, list 14 |
| Integer | decimal, `0x` or `0X` | `as::cx_ulit` (1964) |
| String escapes | the same as in 2.1 | `as::esc_val` (6780) |

`K_WORDS` is a packed table: one byte for the list, two for the value, one for the length, then the word. `as::load_words` (1249) reads it, and a generator can read it the same way.

### 2.8 Where Rux and Rul differ

| Point | Rux | Rul |
|---|---|---|
| Structure | expressions and blocks with braces | one directive or node on each line; braces only in `data seg` and `record` |
| Meaning of a line end | none, except to end a comment | ends the statement |
| Names | `name`, `a.b`, `a::b` | `$node`, `%local`, `NAME` |
| Capabilities | upper case only | upper case, lower case, and with `CAP_` |
| `>>s`, `<u` | operators | do not exist; the opcodes are `ShrS` and `CmpLtU` |
| Contracts, modules, loop labels | yes | no; `proof` lines carry the facts |
| Token dump for tests | `rux --tokens` | none |
| Place of an error | line and column | line only: `ERR line 2: ...` |

### 2.9 Probe of these rules

A throwaway script outside the repository turned the rules of 2.1 and 2.2 into nine regular expressions and compared them with `rux --tokens` on every tracked `.rux` file at `1b7caef9`. All 2,150 files
that `rux` can split gave the same tokens: 909,970 tokens, in kind group, column and text. The other three files hold an `asm` block and are refused on purpose. The run took 3.5 seconds.

A second script checked the first word of each line of the 1,010 `.rul` files: 25,933 of 25,953 lines start with a word of 2.7. The other 20 are in files such as `bad.rul`, `sec.rul` and
`utf_u1.rul`. The twelve that were printed are damaged text on purpose; the other eight were not looked at.

The probe shows that the token rules are right. It does not show that the context rules of 2.3 are.

## 3. Syntax highlighting

### 3.1 Format

| Format | Editors | Strength | Weakness |
|---|---|---|---|
| TextMate grammar (JSON) | VS Code; JetBrains can import it | no build step, one file for each language | works line by line, so context is guessed from nearby words |
| tree-sitter grammar | Neovim, Helix, Zed | a real tree, so also folding and selection | needs its own command and a C compiler; one more grammar to keep equal to the compiler |

Primary: TextMate. The recommended first editor is VS Code, the format needs nothing at run time, and the rules of 2.1 fit it, as the probe shows. tree-sitter comes in E6, because three of the
five editors need it. Both take their words from the same generated lists.

### 3.2 One source for the words

`tools/editors/words.json` assigns each word constant of the compiler to a group. It holds names of constants, not spellings:

```json
{
  "rux": {
    "statement": ["K_S48", "K_S49", "K_S51", "K_S52", "K_S53"],
    "header_clause": ["K_REQ", "K_ENS", "K_CS_KW"],
    "loop_clause": ["K_INV", "K_IT_KW"],
    "ignored": ["K_S4", "K_S100", "K_S101"]
  },
  "rul": { "directive": 15, "opcode": 7, "lane": 8, "capability": 10 }
}
```

`tools/editors/gen.py` then does this:

1. It reads the constants of `rux/rux.rux` and the table `K_WORDS` of `rux/asm.rux`, and takes the spellings from there.
2. It collects every constant that the compiler compares with a token: the arguments of `rx::kw`, `rx::kw1` and `rx::tkeq`. There are 226 of them today (72 in the first two).
   It adds the first words of the tables `K_S265` and `K_S515`.
3. It stops with an error when one of them is in no group, or when a name in `words.json` no longer exists.
4. It writes the grammars, and with `--check` it only compares them with the files in git.

Step 3 is the reason for the generator: when a new keyword enters the compiler, the check turns red and names it. E0 first checks that no other function compares a token with a word.

### 3.3 Scope names

Scopes are the standard TextMate names, so existing color themes work. The suffix is `.rux` or `.rul`.

| Part | Scope |
|---|---|
| Comment | `comment.line.number-sign` |
| String | `string.quoted.double` |
| Escape, valid and invalid | `constant.character.escape`, `invalid.illegal.escape` |
| Integer, hex, float | `constant.numeric.integer`, `constant.numeric.hex`, `constant.numeric.float` |
| Statement words | `keyword.control` |
| Item words and `let`, `var` | `storage.type` |
| `pure` `spec` `kernel` `worker` `coro` `entry` `export` `opaque` `unique` `own` | `storage.modifier` |
| `requires` `ensures` `invariant` `cost` `iterations` `effects` `moves` | `keyword.other.contract` |
| `forall`, `in`, `result` in a contract | `keyword.other.contract`, `variable.language.result` |
| Attribute, `@bound` | `storage.modifier.attribute` |
| Types | `storage.type.primitive` |
| Capability names | `constant.language.capability` |
| Named numbers such as `O_RDONLY` | `support.constant` |
| Built-in functions, `imath::*` | `support.function.builtin` |
| Name after `fn` | `entity.name.function` |
| Name after `struct`, `enum`, `trait` | `entity.name.type` |
| Path after `use` | `entity.name.namespace` |
| Name before `(` | `entity.name.function.call` |
| Loop label | `entity.name.label` |
| Operators | `keyword.operator` |
| Rul directive | `keyword.control.directive` |
| Rul opcode | `support.function.opcode` |
| Rul `$name`, `%name` | `variable.other.node`, `variable.other.local` |
| Rul `key=` | `entity.other.attribute-name` |

Context rules for the words of 2.3, chosen for a grammar that sees one line at a time:

- `cost`, `iterations`, `moves`: only when a blank and then a letter, digit, `_` or `(` follow. So `cost 4 * n + 2` is colored, and `cost = 1`, `cost: i64` and `f(cost)` are not.
- `pure`, `spec`, `kernel`, `pipeline`, `worker`, `coro`: only before `fn`.
- `slot`, `len`, `min`, `max`, `input`, `output`: only on a line that starts with `arena`, and `len(` is the built-in function.
- `result`: only on a line that starts with `ensures`, or that begins inside an `ensures` clause.

A wrong guess gives a wrong color and nothing else. Every known wrong guess goes into the corpus with the color it gets today, so it is visible.

### 3.4 Test method

| Level | What it compares | Needs |
|---|---|---|
| A. Words | generated files equal the files in git; every word constant has a group | Python |
| B. Tokens | the grammar on every tracked `.rux` file against `rux --tokens`: same start, same text, same class (string, number, operator, word). A `#` part must fall outside every token | Node, `vscode-textmate`, `vscode-oniguruma` |
| C. Scopes | hand-reviewed samples in `tools/editors/textmate/tests`, each with a file of expected scopes | the same |

Level B needs no expected files and covers the whole repository, so it finds most mistakes. It cannot see whether a word has the right color; level C is for that. A line of an expected file is
`LINE:COLUMN LENGTH SCOPE`:

```
6:1 6 storage.modifier.rux
6:8 2 storage.type.rux
6:11 4 entity.name.function.rux
```

Level C has at least one sample for each row of 2.4, one for each context rule of 3.3 in both directions (the word as a keyword and as a name), and one Rul file for each form of 2.7. Level B does
not exist for Rul, as `asm` has no token dump, so Rul relies on level C and on the check that the first word of every line of a valid file gets a directive, opcode or name scope.

A new sample is written with `--bless NAME`, as in `rul test --bless`, and its expected file is read by a person before the commit.

## 4. Language server

### 4.1 Form

One process that speaks the Language Server Protocol on its standard input and output: `python3 tools/editors/lsp/rux_lsp.py`. It uses only the Python standard library.

```
editor  <-- JSON-RPC -->  rux_lsp.py  -- starts -->  ruxc, rux, oblig, rul
                              |
                              +-- own tokenizer and index (hover, definition, completion)
```

Why the features split in two:

- Errors come only from the compiler. The server never decides that a program is wrong.
- Hover, definition and completion must work while the text is broken. `rux` stops at the first error and prints nothing else (`rx::fail`, 2375, ends the process), so they cannot wait for it.
  The server uses its own tokenizer with the nine rules of 2.9, and a test keeps it equal to `rux --tokens`.

### 4.2 Feature 1: diagnostics on save

Input: `textDocument/didSave` with a file. Output: `textDocument/publishDiagnostics` for that file and for each module file that has an error.

What to run, by the kind of 2.5:

| Kind | Command | Existing user of the command |
|---|---|---|
| Program | `rux/build/ruxc [--lib=DIR ...] FILE OUT` | `rux/check_employee.sh` |
| Module | `rux NAME --module --lib=...`, then `rux NAME --module --oblig --lib=...` and `oblig` on its output | `one()` in `rux/check_modules.sh` |
| Link module | `rux NAME --lib=...`, without a proof; the server says that no proof was tried | none; `rux` alone was tried on three files |
| Rul | `rux/build/rul check --json FILE` | `rux/check_cli.sh` |
| Sources of the compiler tools | as a program, but with `--no-kernel --lib=rux` | `rux/bootstrap.sh` (241 to 248) |

For a module, NAME is its last two path parts, and the directory above them is the first `--lib`: `examples/employee/staff/field.rux` is `staff/field.rux` with `--lib=examples/employee`.

The messages come in these forms. All but the last two were produced for this plan:

| Form | Example | Severity |
|---|---|---|
| Compiler error | ``m.rux:3:11: undefined name `xx` `` | error |
| Compiler warning | ``v.rux:1:5: warning: the declared `cap` is wider than the program needs; ...`` | warning |
| Proof error, 4 lines | see below | error |
| Verifier error, line only | `v.rux:4: verify error: RegionIndexOutOfBounds { arena r, index: 9, max_len: 8 }` | error |
| Refused module, before its proof errors | `ruxc: the module mods/bad_proof.rux is refused by the proof kernel` | heading, not shown alone |
| Rul error | `ERR line 2: unknown directive 'Foo'` | error |
| No proof | `ruxc: NOT VERIFIED: FILE: REASON` | error at line 1; at the place in REASON when it has one |
| Any other line | | shown at line 1, never dropped |

```
error: call to `f` may not meet its requires
  --> r.rux:6:10
   | cannot show n > 0 for this argument
   = help: pass an argument that is provably in range, or add a `requires` clause to the caller
```

The diagnostic message is the text after `error: `, then the `|` line, then `help: ...`. The four parts are printed by `rux/proof/oblig.rux` (`K_ERR`, `K_ARROW`, `K_BAR`, `K_HELP`, near line 204).

Rules for the parser and the positions:

- The place ends with `:LINE:COLUMN`; split from the right, since a path can contain `:`.
- LINE and COLUMN start at 1 and COLUMN counts bytes. The protocol starts at 0 and counts UTF-16 units by default. Convert with the text of the line.
- The compiler gives no end of the range. Take the token that starts there, from the tokenizer; if none does, one character. For a form without a column, take the whole line.
- An error inside a module has a path such as `staff/field.rux`, not a path from the working directory. `rux --units` gives the file of each module. When `--units` itself fails, use the search order of 2.6.
- The kernel can report the same place many times: `rux/tests/proof/bad_amgm_arg.err` has 18 reports of one kind at 5 places. Equal place and equal text count once.
- `rux` reports only its first error. After it is fixed the next one appears, so one diagnostic does not mean one mistake.
- For Rul, `rul check --json` gives `line` for an assembler error, but `null` and a `node_idx` for a verifier error. Line `node_idx + 1` of the output of `asm --lines` is then the source line, as `ruxc` does it.

A clean run publishes an empty list, for the file and for every module file that had an error before.

### 4.3 Cost of a run on save

Measured with `rux/build` as it was on 2026-12-26, on a 13th generation Core i7-1355U with 12 hardware threads. Another agent worked on the same machine, so the numbers are not exact.

| Command | Time | Runs |
|---|---|---|
| `ruxc examples/employee/employee.rux`, obligation cache filled | 0.94 s (0.85 to 1.22); an earlier series 0.67 to 0.90 | 10, and 3 earlier |
| the same, cache turned off | 1.15 s (0.97 to 1.32) | 10 |
| the same, cache empty at the start | 1.29 s (1.06 to 1.51) | 6 |
| `rux ... --proved` on the same program: names and types only | 0.07 s | 5 |
| `stdlib/zig/array_list.rux` as a module, obligations and kernel, 429 facts | 0.07 s | 1 |
| `ruxc` on the 109 programs `rux/tests/rux/std_*.rux` that must build | 0.15 s; the longest 0.40 s | 1 each |
| `ruxc --no-kernel` on `rux/cli.rux`, 15,051 lines | 0.66 s | 1 |
| `ruxc --no-kernel` on `rux/rux.rux`, 34,912 lines | 4.1 s | 1 |

The first number in a cell with several runs is the median. `examples/employee` is 1,219 lines in four files.

So a run on save is fast enough for programs of this size, and a run on each key is not. A faster first answer is possible: `rux --proved` takes 0.07 s and finds wrong names and types. It
assumes the proof and checks nothing of it, so its silence says nothing. E2 does not use it. Add it only if a second of waiting turns out to disturb the user.

`ruxc --dev` is not a way around the wait: it refuses `examples/employee` with `staff/field.rux:12:8: a cost clause needs a proved program`.

### 4.4 What can go wrong with diagnostics

| Problem | What the server does |
|---|---|
| A proof takes long | One run at a time for each program. A new save stops the old run. After 30 s (a setting) the run is stopped and a warning at line 1 says that the check did not finish; the old errors are removed, as they may be wrong |
| `ruxc` starts child processes | Start it in its own process group and stop the whole group |
| A stopped `ruxc` leaves its temporary files: 23 of them in a trial with the employee program | Give each run its own `TMPDIR` under a directory of the server, and remove that directory after the run. OUT is in it as well |
| The program cannot be proved (`NOT VERIFIED`) | This is an error, as in `ruxc`. The server never passes `--allow-unverified` by itself |
| The obligation cache | `ruxc` keeps obligations in `$HOME/.cache/rux-oblig` and nothing removes old entries (`rux/README.md`); here it has 1,226 files and 102 MB. The key includes the hash of the `rux` binary and of each source, and the kernel checks every entry again, so an old entry is not used for new text. A save writes new entries, though, so the server sets `RUX_OBLIG_CACHE` to empty. By the table this costs about 0.2 s on the employee program |
| The build is older than the sources | `rux/build` is not in git (`.gitignore`), so after a `git pull` it can be old, and its errors are those of the old compiler. When `rux/rux.rux` or `rux/proof/oblig.rux` is newer than its binary, the server shows one message with `sh rux/bootstrap.sh`. It does not build by itself |
| No build at all | One message with the same command. Hover, definition and completion still work |
| A module is saved, but the error is in a program that uses it | The module is checked alone. Its programs are checked when they are saved. Checking all of them is not planned |
| The file changed after the save | Publish with the version of the save, and drop the result when a newer save exists |
| The path of `ruxc` comes from a project setting | A foreign project could then start any program. The path is read only from the user's own settings or from the environment, never from the opened folder |

The server never runs a program that it has compiled.

### 4.5 Feature 2: hover

Input: file and position. Output: Markdown with the signature, the contract and the comment above the function.

```
fn get(i: i64) -> i64
  requires 0 <= i && i < 4
  ensures result >= 0
  cost 6
```

- How: the index keeps, for each `fn`, the tokens from its first modifier to the `{`, and the block of comment lines directly above. Hover prints the source text unchanged.
- Also for `const` (the expression), `arena` (the declaration), `struct` and `enum` (the declaration), and `extern` (the line).
- Built-in functions: the name and the group. A text that explains each one does not exist in the repository in a form a program can read, so there is none in E3.
- Reuses: the token rules of `rx::lex`, checked against `rux --tokens`. No compiler mode prints signatures with positions; `--ast` has neither positions nor contracts.
- Cost: to be measured. The target in the test of E3 is 100 ms.
- What can go wrong: a wrong function when a name is hidden. Definition and hover use the same lookup, so one test covers both. The type of a local variable without a written type is not known, so hover
  says only `let NAME`.

### 4.6 Feature 3: go to definition

Input: file and position. Output: a file and a range, or nothing.

The lookup for the token under the cursor, in this order:

1. A local name: the last `let`, `var` or parameter with this name before the position, in the same function and in an open block. A loop label goes to its loop.
2. An item of the same file whose full name is the token. This comes before modules because of names such as `rx::fail`.
3. A field path `a.b`: the part under the cursor. `a` is looked up as in 1 and 2; `b` is a field of its struct, or a member when `a` is an enum.
4. A qualified name `q::rest`: the `use` with qualifier `q`, then the item `rest` in that file.
5. A name from the braces of a `use`: the item, or the prefix.
6. On the path of a `use`: the first line of the file.
7. A built-in name: no result.

Each module file is found with the search order of 2.6. For a file that is itself a module, the program is unknown, so the directory above the module's directory takes the place of the program's directory.

- Reuses: the rules of `doc/design/rux-modules.md`. `rux --units` is the reference in the test: for every program of the corpus, the server must find the same files.
- Cost: to be measured. The index of a file is kept until its text changes.
- What can go wrong: two programs in different directories may give one module path two files; the server then uses the directory of the file that has the `use`. A region of a module is private, so
  `store::store_mem` gives no result, as in the compiler.

### 4.7 Feature 4: completion

Input: file, position and the text before it. Trigger characters: `.` and `:`. Output: a list of names with kind and signature.

| Text before the cursor | List |
|---|---|
| `q::` | the exported items of the module with qualifier `q`; the items of the file that start with `q::` |
| `imath::` in `requires`, `ensures`, `invariant`, `cost`, `iterations` | `min`, `max`, `ilog2`, `pow2` with their parameters |
| `imath::` in a body | only the items of a module with this qualifier, because a body cannot call the four ghost functions (`doc/design/cost-clauses.md`, section 1) |
| `r[i].`, or `x.` with a known struct | the fields of the struct |
| `NAME.` with an enum | its members |
| `use D.` | the files `D/*.rux` of the search directories |
| `cap `, or a `\|` after it | the capability names |
| `@` | the attributes that are allowed there |
| a word | locals, items of the file, names in braces, qualifiers, built-ins, keywords that fit the place |

- Reuses: the word lists of 3.2 and the index of 4.6.
- Cost: to be measured. The target in the test of E5 is 100 ms on `rux/rux.rux`, the largest file.
- What can go wrong: the text is incomplete at this moment (`list::` with nothing after it), so the tokenizer must not fail. An unknown byte becomes a token of its own.

### 4.8 Feature 5: formatting

There is no formatter and no written style. The sources use two spaces, and all of the compiler's long files are edited by hand. A formatter must keep each comment, and `rux` drops comments in the lexer, so it
cannot be built on `rux --ast`. Recommendation: not now. If the user wants it, E7 starts with a decision on the style. The safety test is strong and cheap: the output of `rux --tokens` without the positions
must be equal before and after, and so must the list of comments.

## 5. Editor targets

| Editor | Highlighting | Language server | Phase | Notes |
|---|---|---|---|---|
| VS Code | TextMate | yes | E1, then E2 to E5 | recommended first target |
| Neovim | tree-sitter | yes, with a few lines of settings | E6; the server from E2 | it can run without a window, so a script can test it. Until E6 it has errors but no colors |
| Helix | tree-sitter | yes, through its language file | E6 | not installed here |
| Zed | tree-sitter | yes, through an extension | E6 for colors; the server later | not installed here; the server part of an extension needs separate work |
| JetBrains | TextMate, by importing the folder | no | E1, as a side result | highlight only. A server there needs a plugin and depends on the product; not planned |

What the table says about Helix, Zed and JetBrains is general knowledge, not checked for this plan (section 9). E6 starts with checking it.

First target: VS Code. It is installed on the machine, it takes the primary grammar without a build step, and its grammar engine exists as a package for Node, so the tests run without an editor.

## 6. Phases

### 6.1 Rules for every phase

- The red test is committed first and fails for the reason that is given. The deliverable follows in a second commit.
- All acceptance tests are parts of one new script, `rux/check_editor.sh PART`; without PART it runs all. Each part prints `PASS` or `FAIL` lines and a last line
  `editor PART: pass=N fail=M`, and its exit code is 0 only when M is 0.
- No phase changes a file of the compiler, the kernel, the tests or the examples. The script checks this with `git diff --name-only` against the commit before the phase; allowed are `tools/editors/`,
  `rux/check_editor.sh`, `doc/design/tooling-plan.md`, `.gitignore` and `README.md`.

The gate G for every phase is the list of `doc/design/cost-coverage.md` section 8: `check_cost.sh`, `check_lean.sh` (it is `tools/crosskernel/check_lean.sh`) and the gates of C.3 in
`doc/design/crosskernel-and-cost.md`:

| Group | Gates |
|---|---|
| Build | `bootstrap.sh`: stage 2 equals stage 3 |
| Language and proof | `rul test rux/tests/rux`, `check_proof`, `check_modules`, `check_jumps`, `check_arena`, `check_arena_grow`, `check_oblig_cache`, `check_ruxc_src`, `check_rux_comments` |
| Verifier and backends | `check_vfy`, `check_x64`, `check_cli`, `check_m7`, `check_summary`, `check_tier0`, `check_wasm` |
| Programs | `check_employee`, `check_employee_rules`, `rux/tests/attack/run.sh`, `rux/tests/attack_div/run.sh`, `rux/tests/shared/run.sh` |
| Cost | `check_cost.sh`, `tools/crosskernel/check_lean.sh` |

The counts in C.3 are from an earlier head. E0 runs the list once and writes down the counts of its own head; later phases compare with those. The groups can run at the same time after the build, except
`rux/tests/attack_div/run.sh`: one of its programs must start 5,000 threads within 5 seconds, so it runs alone (`doc/design/rux-refactor.md`, 612).

Order:

```
E0 words -> E1 colors in VS Code -> E6 tree-sitter
   |
   +-----> E2 errors on save -> E3 hover -> E4 definition -> E5 completion -> E7 formatter, if wanted
```

E1 and E2 do not depend on each other. E1 comes first because it is smaller and shows a result at once.

### 6.2 E0: words and corpus

| Part | Content |
|---|---|
| Entry condition | decisions T1, T2 and T3 of section 8; `rux/build` is current; the counts of gate G are written down |
| Deliverable | `tools/editors/words.json`, `tools/editors/gen.py` (reads and checks; writes nothing yet), `tools/editors/tokens.py` (the tokenizer of 2.9), `rux/check_editor.sh` with the parts `words` and `tokens` |
| Red test first | `check_editor.sh words` fails, as no constant has a group and all of them are listed |
| Acceptance | `words`: each constant of 3.2 is in exactly one group. A copy of `rux.rux` in a temporary directory with one more `rx::kw` constant makes it fail and name the constant. `tokens`: `tools/editors/tokens.py` equals `rux --tokens` on every tracked `.rux` file that `rux` can split; the files it cannot split are exactly those with a `K_LEAK_ASM` message |
| Gate | G |

### 6.3 E1: colors in VS Code

| Part | Content |
|---|---|
| Entry condition | E0; decision T5 on the packages from npm |
| Deliverable | `tools/editors/textmate/rux.tmLanguage.json` and `rul.tmLanguage.json`, both generated; `tools/editors/textmate/tests`; `tools/editors/vscode` with `package.json`, the language settings (comment sign, brackets) and no program code; `node_modules/` in `.gitignore` |
| Red test first | `check_editor.sh scopes` with the samples of 3.4 and their expected scopes fails: the grammar file does not exist |
| Acceptance | `gen`: `gen.py --check` finds no difference. `scopes`: levels B and C of 3.4 pass. `vscode`: a script checks that each path in `package.json` exists and that the extensions are exactly `.rux` and `.rul` |
| Gate | G, and the parts of E0 |

### 6.4 E2: errors on save

| Part | Content |
|---|---|
| Entry condition | E0; decision T4 |
| Deliverable | `tools/editors/lsp/rux_lsp.py` with start, stop, open, change, save and diagnostics; `tools/editors/lsp/client.py`, a small test client; the part of the VS Code extension that starts the server; the settings for Neovim in `tools/editors/README.md` |
| Red test first | `check_editor.sh diagnostics`: the client opens and saves a copy of `rux/tests/proof/bad_and_index.rux` and waits for an error at 9:18 with the `help` line. It fails, as there is no server |
| Acceptance | the cases below, all through the client, in temporary copies |
| Gate | G, and the parts of E0 and E1 |

Cases of `diagnostics`:

| Case | Expected |
|---|---|
| the program of the red test | the same place, text and `help` as `ruxc` prints |
| every `rux/tests/proof/bad_*.rux` with an `.err` file | the set of places and texts equals the set in the `.err` file |
| `rux/tests/rux/mod_proof_alone.rux` | the error is published for the file `mods/bad_proof.rux`, not for the program |
| `stdlib/zig/array_list.rux`, a module | no diagnostic; in particular not ``the program has no `entry fn` `` |
| a string with `é` before the error on the same line | the range starts at the right character |
| a program that is corrected and saved again | an empty list |
| a program outside the proof, as in `rux/check_unverified.sh` | one error with `NOT VERIFIED` |
| a Rul file with an unknown directive on line 2 | an error on line 2 |
| a false `ruxc` that sleeps, limit 1 s | the warning, and no process of the group is left |
| two saves in quick succession | only the result of the second |
| `examples/employee/employee.rux` | an empty list, within 10 s |
| after all cases | the obligation cache in a private `HOME` has no new file, and no temporary file is left |

### 6.5 E3: hover

| Part | Content |
|---|---|
| Entry condition | E2 |
| Deliverable | `tools/editors/lsp/index.py` and the hover answer |
| Red test first | `check_editor.sh hover`: hover on a call of a function with `requires`, `ensures` and `cost` returns nothing |
| Acceptance | a table of file, position and expected text, with one row for each kind of item in 4.5. For every `fn` in `stdlib` and `examples`: hover on its name gives exactly the source text from the modifier to the `{`. A row in a file with a syntax error further down still works. The median answer on `rux/rux.rux` is under 100 ms |
| Gate | G, and the earlier parts |

### 6.6 E4: go to definition

| Part | Content |
|---|---|
| Entry condition | E3 |
| Deliverable | the lookup of 4.6 for definition, and hover uses it too |
| Red test first | `check_editor.sh definition`: from `arith::double` in `rux/tests/rux/mod_use_basic.rux` to its line in `rux/tests/rux/mods/arith.rux`; no result |
| Acceptance | one row for each of the seven steps of 4.6; `mod_qualified_two.rux` goes to two different files; a region of a module gives no result; for every program with a `use D.F` the files that the server finds equal those of `rux --units` |
| Gate | G, and the earlier parts |

### 6.7 E5: completion

| Part | Content |
|---|---|
| Entry condition | E4 |
| Deliverable | the lists of 4.7 |
| Red test first | `check_editor.sh completion`: `imath::` in an `ensures` must offer exactly `ilog2`, `max`, `min`, `pow2`; the list is empty |
| Acceptance | one row for each line of the table in 4.7, with names that must be there and names that must not, among them `imath::` in a body and a private region after `q::`. The median answer on `rux/rux.rux` is under 100 ms |
| Gate | G, and the earlier parts |

### 6.8 E6: tree-sitter for Neovim, Helix and Zed

| Part | Content |
|---|---|
| Entry condition | E1; the `tree-sitter` command and a C compiler are available; the notes on the editors in section 5 are checked against their documentation |
| Deliverable | `tools/editors/tree-sitter-rux` and `tools/editors/tree-sitter-rul`: the grammar with its generated word lists, the generated C parser, `queries/highlights.scm`; settings for the three editors in `tools/editors/README.md` |
| Red test first | `check_editor.sh treesitter`: the first sample of 3.4 has no tree |
| Acceptance | every tracked `.rux` file that `rux` lowers without an error gives a tree without an error node; the leaves equal `rux --tokens`; the colors of the samples fall in the same groups as those of TextMate. `check_editor.sh neovim`: Neovim without a window opens a sample, gets a color group for `requires`, and receives an error from the server |
| Gate | G, and the earlier parts |

The grammar describes items, blocks and expressions, not types or names. As words are not reserved, the context rules of 2.3 become places in the grammar, which is more exact than the guesses of 3.3.

### 6.9 E7: formatter, only on request

| Part | Content |
|---|---|
| Entry condition | the user wants it and has decided the style; E5 |
| Deliverable | `textDocument/formatting` in the server |
| Red test first | `check_editor.sh format`: a sample with wrong indentation comes back unchanged |
| Acceptance | on every tracked `.rux` file, in a temporary copy: equal tokens and equal comments before and after, and a second run changes nothing |
| Gate | G, and the earlier parts. The sources of the repository are not reformatted in this phase |

### 6.10 Risks

| Risk | Sign | Answer |
|---|---|---|
| The two grammars drift apart from the compiler | part `words` or `tokens` is red after a compiler change | the author of the compiler change runs `gen.py` and assigns the new word to a group |
| A message of `ruxc` changes its form | a case of `diagnostics` is red | adapt the parser; unknown lines are shown at line 1 meanwhile |
| Large programs take longer than now | the measured time in 4.3 grows | first show the result of `rux --proved`, then that of `ruxc` |
| A package from npm disappears or changes | `scopes` fails in installation | exact versions with checksums in `package-lock.json`; levels A and the token test in Python do not need it |

## 7. For coding agents

These are rules, not suggestions. Paths are from the root of the repository.

Where things are:

| Path | Content | Edit by hand |
|---|---|---|
| `tools/editors/words.json` | groups of word constants | yes |
| `tools/editors/gen.py` | the generator | yes |
| `tools/editors/tokens.py` | the tokenizer that the server uses | yes |
| `tools/editors/grammar.py` | the patterns around the words | yes |
| `tools/editors/generated.json` | the words and the punctuation, for the tokenizer and the server | no, generated |
| `tools/editors/vscode/syntaxes/*.tmLanguage.json` | the grammars | no, generated |
| `tools/editors/tests/scopes/NAME.rux`, `NAME.rul`, with `.scopes` added | samples and expected scopes | samples yes; `.scopes` with `--bless`, then read |
| `tools/editors/tests/` | the tests that `check_editor.sh` starts | yes |
| `tools/editors/vscode/` | the extension | yes |
| `tools/editors/lsp/rux_lsp.py`, `checks.py`, `messages.py`, `source.py`, `client.py` | protocol, runs of the compiler, its messages, positions, test client; `index.py` comes with E3 | yes |
| `tools/editors/tree-sitter-rux/`, `tools/editors/tree-sitter-rul/` | grammars of E6 | the grammar yes; `src/` is generated |
| `rux/check_editor.sh` | all tests of this plan | yes |

Commands. They exist only after the phase that makes them:

| Purpose | Command | From |
|---|---|---|
| Build the compiler | `sh rux/bootstrap.sh` | exists |
| Tokens of a file | `rux/build/rux NAME.rux --tokens < FILE` | exists |
| Check a program | `rux/build/ruxc FILE.rux OUT` | exists |
| Check a module | `sh rux/check_modules.sh LIBDIR LIBDIR/DIR/FILE.rux` | exists |
| Write the grammars | `python3 tools/editors/gen.py` | E1 |
| Compare the grammars | `python3 tools/editors/gen.py --check` | E1 |
| All editor tests | `sh rux/check_editor.sh` | E0 |
| One part | `sh rux/check_editor.sh tokens` | E0 |
| Accept a sample | `sh rux/check_editor.sh --bless NAME` | E1 |
| Start the server | `python3 tools/editors/lsp/rux_lsp.py` | E2 |

Environment variables:

| Variable | Meaning | State |
|---|---|---|
| `RUX_HOME` | root of the repository whose `rux/build` the server uses. Without it: the tree that holds the server | new in E2 |
| `RUX_LSP_TIMEOUT` | limit of one check in seconds, 30 without it | new in E2 |
| `RUX_LSP_LOG` | a file for the log. Without it there is no log; standard output belongs to the protocol | new in E2 |
| `RUX_OBLIG_CACHE` | cache of `ruxc`; the server sets it to empty for its runs | exists, `rux/README.md` |
| `RUX_GATE_CACHE` | cache of slow gates; do not change it | exists, `rux/run_cache.sh` |
| `TMPDIR` | the server sets it for each run | standard |

Rules:

1. No comments in code. An explanation goes into this file or into `tools/editors/README.md`. All text is in English (`CONTRIBUTING.md`, section 2).
2. The names are Rux with `.rux`, and Rul with `.rul`. `.rxi` is an old extension that the compiler refuses; do not register it.
3. A word of the language is never typed into a grammar, the server or a test helper. It comes from the compiler through `words.json`. Samples are the exception.
4. A generated file is changed by changing its source and running `gen.py`. Both go into the same commit.
5. The server uses the Python standard library only. Packages from npm are for tests and for the VS Code extension, with exact versions.
6. The server does not change files in the opened folder, does not run compiled programs, does not use the network, and does not build the compiler.
7. The server does not repair or shorten a compiler message. If a message is unclear, report it; do not translate it.
8. If `rux --tokens` and `tools/editors/tokens.py` differ, the compiler is right.
9. A gate that is red before the change is reported with its output; it is not repaired on the way. A count that changes stops the work.
10. Commit the red test first. Add files with explicit paths, because other agents work in the same tree.

## 8. Decisions for the user

T1 to T7 are decided; see the top of this file. The table keeps the reasons.

| # | Question | Recommendation | What follows |
|---|---|---|---|
| T1 | Which editor first? | VS Code | the TextMate grammar is primary. With Neovim first, E6 would come before E1 and the machine would need the `tree-sitter` command |
| T2 | Are the grammars generated from one source, or written by hand? | generated, with the compiler as the source of the words | a new keyword turns a test red until it has a group. By hand is quicker on the first day, and 226 constants then have to be compared by eye. The patterns around the words stay written by hand in `gen.py` in both cases |
| T3 | Where do the files live? | `tools/editors/` in this repository | the grammar and the compiler change in one commit. A separate repository is easier to publish but can lag behind |
| T4 | In which language is the server written? | Python, standard library only | see below |
| T5 | May tests use packages from npm? | yes: `vscode-textmate`, `vscode-oniguruma` and, for the extension, `vscode-languageclient`; exact versions, never needed by the compiler | without them the grammar can be tested only with an imitation of the VS Code engine |
| T6 | Is a program without a proof an error or a warning in the editor? | an error, as in `ruxc` | a warning would hide that `ruxc` writes no program |
| T7 | A formatter? | not now | E7 stays empty; the style has to be decided first |
| T8 | License and distribution of the extension | not decided; DECIDED by the user on 2026-12-27 (master plan U5): the extension is not published until the licence is decided | the list below |

T4 in detail. "Reuse the compiler" can mean two things: call its programs, or use its code inside the server.

| Language | Reuse | For | Against |
|---|---|---|---|
| Python | calls `ruxc`, `rux`, `oblig` | the compiler stays unchanged; the repository already uses Python for checks, for example `rux/check_conv.py` and `tools/cost/interpret.py`; quick to change | the token rules exist twice, held together by a test; the user needs Python |
| Rux | could use the code itself, later | one language, no second tokenizer | `rx::fail` ends the process at the first error, the compiler is one program with fixed regions and not a module, and a server needs JSON, processes and time limits. The compiler would have to be rebuilt first |
| TypeScript | calls the same programs | comes with VS Code | other editors would need Node; the repository has no TypeScript |
| Rust | calls the same programs | one fast binary | Cargo is not installed here and the Rust sources are no longer in this tree |

The recommendation is Python with calls. If the compiler later gets a mode that reports all errors and a table of names with positions, the server can use it, and the second tokenizer can go. That mode is
not part of this plan.

T8: what needs a decision before anything is published. Until then the extension is installed from the folder.

- The license of the extension. The repository is under MIT or Apache-2.0 (`LICENSE-MIT`, `LICENSE-APACHE`); whether the extension takes the same pair is open.
- The name and the logo. `TRADEMARK.md` section 2 allows descriptive names for tools that work with Rul, and forbids the impression of an official endorsement where none exists. It does not mention Rux.
- The place: the Marketplace of Microsoft, Open VSX, a file in a GitHub release, or none.
- The publisher account and who holds its keys.
- Whether the compiler is inside the extension or installed separately. The programs in `rux/build` are made for x86-64 Linux, so an extension with them works only there.
- Which version of the extension belongs to which version of the compiler, and who releases it.
- The licenses of the npm packages that would be shipped with it.

## 9. Not checked in this plan

- No grammar, server or extension was written. The probes of 2.9 were throwaway scripts outside the repository and are not kept.
- No gate was run, so whether they are green at this head is unknown. The counts in C.3 of `crosskernel-and-cost.md` were read, not confirmed.
- That the constants given to `rx::kw`, `rx::kw1` and `rx::tkeq` are all the words of Rux. The context rules of 3.3 were not tried on the sources.
- What Helix, Zed and JetBrains support, and the names and versions of the npm packages. This is general knowledge and was not looked up.
- The cost of hover, definition and completion: to be measured. The limits of 100 ms and 30 s are targets, not measurements.
- The times in 4.3 are from one machine that was in use by another agent. The time of a proof for a program much larger than `examples/employee` is to be measured, also on other machines.
- The JSON output of `rul check --json` was seen for one assembler error and one verifier error, not for every kind.
- macOS and Windows. `ruxc` is a shell script that makes x86-64 Linux programs; an editor on another system would need the server on a Linux machine.
- The `.rux` files in `packages`, `bench` and `perf` were part of the token probe, but were not looked at as targets for the server.
- Large files in an editor: whether VS Code colors the 34,912 lines of `rux/rux.rux` without a delay is to be measured.

## 10. What was built, and where it differs

Built on branch `tooling-impl` on 2026-12-26, phases E0, E1 and E2. `tools/editors/README.md` says how to install and use it.

| Point | In the plan | As built | Reason |
|---|---|---|---|
| Place of the grammars | `tools/editors/textmate` | `tools/editors/vscode/syntaxes` | VS Code reads only files inside the folder of the extension; a second copy could differ |
| Words compared outside `rx::kw`, `rx::kw1`, `rx::tkeq` | E0 checks that there are none | there are: `rx::srceqs`, `rx::bufmut_at`, `rx::ob_pfx`. All words they compare are in `words.json` | the check also names a new function that reads the source and the constants together |
| Expected scopes | `LINE:COLUMN LENGTH SCOPE` | the text of the token follows | a person has to read the file |
| Level B for Rul | none | the first word of each line, on every Rul file that `asm` accepts | `asm` decides which files are valid |
| `check_editor.sh extension` | not planned | a real VS Code without a window, under `xvfb-run`: edit, save, error, correction | the other parts do not run `extension.js` |
| Installing without publishing | "installed from the folder" | `tools/editors/vscode/pack.py` writes a `.vsix` for this machine | VS Code ignores a linked folder; tried with 1.140.0 |
| Which files changed | the script compares with git | not in the script | after a merge the comparison would also see the work of others |
| `rul check` on a module | not mentioned | `--module` when a line starts with `import`, `export` or `link_meta` | without it a correct module gets an error |
| A module is saved | its own errors are new | errors that a program had found in this file are removed too | they belong to the text before the save |

Facts found while building:

- After a string over two lines the compiler counts one line too few, for tokens and for errors. The server finds the token by the count of the compiler, so its range is right.
- `rux` gives no place when `asm` refuses the lowered text (`ERR line 2: ...`). This line number is not one of the `.rux` file, so the message is shown on line 1.
- `rux/issue/parts/*.rux` are pieces of one program. Saved alone, each is checked as a module and can show errors that the joined program does not have.
- VS Code starts the extension when the first `.rux` or `.rul` file is opened. A save before the server runs, about a second, is not checked; the next save is.

E6, built on 2027-01-02:

| Point | In the plan | As built | Reason |
|---|---|---|---|
| Words in the grammar | generated word lists | `grammar.js` writes each keyword where it stands and refuses one that `words.json` does not have; `gen.py` writes the highlight queries from the lists | a grammar needs `if` and `while` as different places. `gpu`, `on` and `workgroup` are not in `words.json` and are listed in `grammar.js` |
| Tokens that need the next character | none | `src/scanner.c` reads comments, string content, `<u`, `>u` and `>>s` | a comment may hold NUL bytes, and `Str<u8>` must not read `<u` |
| Queries for Helix | one file for each language | also `queries/helix/highlights.scm` | Helix themes have other scope names |
| Colors | the same groups as TextMate | the differences of the samples are listed in `tests/treesitter.differences` and read by a person | in most of them TextMate guesses from one line and the tree is right |
| Files that must parse | every `.rux` file that `rux` lowers | the same, and every `.rul` file that `asm` accepts | |
| Neovim | 0.11 | tried with 0.9.5 of Ubuntu 24.04, the server started with `vim.lsp.start` | the version the machine could install from its package list |
| Helix, Zed | settings | settings in the README, not tried | not installed. The `path` key of a Zed grammar is not in Zed's page on languages |

