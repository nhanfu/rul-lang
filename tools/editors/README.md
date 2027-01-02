# Editor support for Rux and Rul

Colors for `.rux` and `.rul` in VS Code, Neovim, Helix and Zed, and the errors of `ruxc` when a file is saved. The design and its reasons are in `doc/design/tooling-plan.md`.

## What is needed

- The compiler: `sh rux/bootstrap.sh` builds it in `rux/build`.
- Python 3 for the language server. It uses the standard library only.
- Node with npm, for the VS Code client and for the tests of the grammars.
- A C compiler, to build the tree-sitter parsers for Neovim and Helix.

## VS Code

The extension is not published. This installs it from this folder:

```
cd tools/editors/vscode && npm ci --ignore-scripts
python3 pack.py /tmp/rux.vsix && code --install-extension /tmp/rux.vsix
```

The package holds the path of this repository and starts the language server from here, so it works only on this machine. After a change in `tools/editors/vscode`, run the two
commands of the last line again. A link to the folder in `~/.vscode/extensions` does not work, because VS Code ignores folders that it did not install itself.

| Setting | Meaning |
|---|---|
| `rux.home` | root of the repository whose `rux/build` is used; empty means the tree that holds the server |
| `rux.libraries` | more library directories, absolute paths |
| `rux.python` | the Python program, `python3` without it |
| `rux.timeout` | seconds after which one check is stopped, 30 without it |

They are read when VS Code starts, and only from the settings of the user. A project cannot change them, because `rux.home` and `rux.python` name programs that are started.

## Neovim 0.11 or newer

Colors come from the tree-sitter parsers, errors from the language server. Put the path of this repository in place of `REPOSITORY`.
Build the two parsers and link their queries once, and again after a change in `tools/editors/tree-sitter-*`:

```sh
E=REPOSITORY/tools/editors
S=${XDG_DATA_HOME:-$HOME/.local/share}/nvim/site
for l in rux rul; do
  mkdir -p "$S/parser" "$S/queries/$l"
  src=$E/tree-sitter-$l/src
  cc -shared -fPIC -O1 -I "$src" "$src"/*.c -o "$S/parser/$l.so"
  ln -sf "$E/tree-sitter-$l/queries/highlights.scm" "$S/queries/$l/highlights.scm"
done
```

In `init.lua`:

```lua
vim.filetype.add({ extension = { rux = "rux", rul = "rul" } })
vim.api.nvim_create_autocmd("FileType", { pattern = { "rux", "rul" }, callback = function() vim.treesitter.start() end })
vim.lsp.config("rux", {
  cmd = { "python3", "REPOSITORY/tools/editors/lsp/rux_lsp.py" },
  filetypes = { "rux", "rul" },
})
vim.lsp.enable("rux")
```

`sh rux/check_editor.sh neovim` tries the build, the colors and an error of the server. It ran with Neovim 0.9.5, which has no
`vim.lsp.config`, so the test starts the server with `vim.lsp.start`; the three `vim.lsp` lines above were not run on 0.11.

## Helix

Not tried: Helix is not installed where this was written. In `~/.config/helix/languages.toml`, once for `rux` and once for `rul`:

```toml
[[language]]
name = "rux"
scope = "source.rux"
file-types = ["rux"]
comment-token = "#"
indent = { tab-width = 2, unit = "  " }
language-servers = ["rux"]

[language-server.rux]
command = "python3"
args = ["REPOSITORY/tools/editors/lsp/rux_lsp.py"]

[[grammar]]
name = "rux"
source = { path = "REPOSITORY/tools/editors/tree-sitter-rux" }
```

Then `hx --grammar build`, and copy `tree-sitter-rux/queries/helix/highlights.scm` to `~/.config/helix/runtime/queries/rux/`
(the same for `rul`). The files in `queries/helix` have the scope names of Helix themes.

## Zed

Colors only, and not tried: Zed is not installed where this was written, and a language server needs an extension with Rust code,
which is not written. Make a folder with these files, then run the command `zed: install dev extension` on it. `REV` is a commit of
this repository (`git rev-parse HEAD`). The `path` key is not in Zed's page on languages.

`extension.toml`:

```toml
id = "rux"
name = "Rux"
version = "0.1.0"
schema_version = 1

[grammars.rux]
repository = "file://REPOSITORY"
rev = "REV"
path = "tools/editors/tree-sitter-rux"
```

`languages/rux/config.toml`, with a copy of `tree-sitter-rux/queries/highlights.scm` beside it:

```toml
name = "Rux"
grammar = "rux"
path_suffixes = ["rux"]
line_comments = ["# "]
tab_size = 2
```

For Rul, add the same two parts with `rul` in place of `rux`.

## Hover, go to definition and completion

Both editors that use `lsp/rux_lsp.py` get them for `.rux` files. Hover on a name shows the signature and the contract of a function (or the declaration of a `const`, `arena`,
`struct` or `enum`) and the comment above it; on a local, its declaration; on a built-in word, its group. Go to definition goes to a local, an item of the file or of a module, a
field or an enum member, and from a `use` path to the module.
Completion offers the exported items after `q::`, fields after `x.` and `r[i].`, enum members, the files after `use D.`, capabilities after `cap`, attributes after `@`, the four
`imath::` functions in a contract, and otherwise the locals in scope, the items and the words that fit (`lsp/complete.py`, 4.7). It reads the text the editor has open, so a syntax error further down does not stop it. The lookup is in `lsp/index.py`
(`doc/design/tooling-plan.md` 4.5 and 4.6).

## What the errors mean

- A check runs when a file is saved, not when it is opened or edited.
- `rux` stops at its first error. The next one appears after the first is corrected.
- A program that is not proved is an error, as in `ruxc`.
- A module is checked alone. A program that uses it is checked when the program is saved.
- A link module, for example `stdlib/base64.rux`, is checked without a proof. A note on line 1 says so.

Environment variables of the server: `RUX_HOME`, `RUX_LSP_TIMEOUT` (seconds), and `RUX_LSP_LOG` (a file for the log).

## Changing the language

The words come from `rux/rux.rux` and `rux/asm.rux`. When a new keyword enters the compiler, `sh rux/check_editor.sh words` fails and names its constant:

1. Put the constant in a group of `words.json`. A word that no editor colors goes into `ignored`.
2. Run `python3 tools/editors/gen.py`. It writes `generated.json`, the two TextMate grammars and the highlight queries of tree-sitter.
3. A change of the syntax also goes into `tree-sitter-rux/grammar.js`. Then run `tree-sitter generate --abi 14` in that folder (the command is
   `tests/node_modules/.bin/tree-sitter`) and `gen.py` again. The part `treesitter` fails until the grammar parses every file.
4. Add the word to a sample in `tests/scopes`, run `sh rux/check_editor.sh --bless NAME.rux` and `sh rux/check_editor.sh treesitter --bless`, and
   read the differences.

A new function of the compiler that compares source text with words is also named. Add it to `comparers` when it takes a constant, and to `readers`.

The colors of some words are guesses from the same line, because Rux has no reserved words. The known wrong guesses are in `tests/scopes/guesses.rux`.

## Tests

`sh rux/check_editor.sh` runs all parts; `sh rux/check_editor.sh PART` runs one.

| Part | What it checks |
|---|---|
| `words` | every word of the compiler has one group, and the generated files are current |
| `tokens` | `tokens.py` splits every `.rux` file as `rux --tokens` does |
| `scopes` | the grammars split every file in the same way, and the samples have the expected scopes |
| `vscode` | the files of the extension and the versions of its packages |
| `diagnostics` | the server, through a small client |
| `definition` | hover and go to definition, through the same client; the modules the server finds are those of `rux --units` |
| `completion` | the lists of 4.7, through the same client |
| `treesitter` | the parsers are those of `grammar.js`; every `.rux` file that `rux` lowers and every `.rul` file that `asm` accepts parses, and the leaves are the tokens of `rux --tokens`; the samples get the colors of TextMate but for `tests/treesitter.differences` |
| `neovim` | the parsers compile, Neovim without a window gives a contract word and an opcode their groups, and gets an error from the server; needs `nvim` |
| `extension` | the same inside VS Code; needs `code` and `xvfb-run` |

The first run fetches the npm packages, and the `tree-sitter` command from its GitHub release.
