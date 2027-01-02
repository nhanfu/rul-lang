# Editor support for Rux and Rul

Colors for `.rux` and `.rul` in VS Code, and the errors of `ruxc` when a file is saved. The design and its reasons are in `doc/design/tooling-plan.md`.

## What is needed

- The compiler: `sh rux/bootstrap.sh` builds it in `rux/build`.
- Python 3 for the language server. It uses the standard library only.
- Node with npm, for the VS Code client and for the tests of the grammars.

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

Errors only, no colors yet. Put the path of this repository in place of `REPOSITORY`:

```lua
vim.filetype.add({ extension = { rux = "rux", rul = "rul" } })
vim.lsp.config("rux", {
  cmd = { "python3", "REPOSITORY/tools/editors/lsp/rux_lsp.py" },
  filetypes = { "rux", "rul" },
})
vim.lsp.enable("rux")
```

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
2. Run `python3 tools/editors/gen.py`. It writes `generated.json` and the two grammars.
3. Add the word to a sample in `tests/scopes`, run `sh rux/check_editor.sh --bless NAME.rux`, and read the difference.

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
| `extension` | the same inside VS Code; needs `code` and `xvfb-run` |

The first run fetches the npm packages.
