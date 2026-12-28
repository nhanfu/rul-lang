# packages: code with its own capabilities

A package is a folder with `package.toml` and `NAME.rux`. The program names it in `rux.toml`, grants it capabilities
and says `use NAME`. A package cannot take a region of the program, so it gives and takes values and bytes.

```toml
# rux.toml                      # pkgs/greet/package.toml
name = "app"                    # name = "greet"
version = "0.1.0"               # version = "0.1.0"
entry = "main.rux"              # caps = []
                                # exports = ["hello"]
[dependencies.greet]
path = "pkgs/greet"

[permissions.root]
caps = ["STDIO"]

[permissions.greet]
caps = []
```

Packages of this repository: `packages/decimal`, `csv`, `regex`, `pg`, `ui`, `verify`; each has a README.
