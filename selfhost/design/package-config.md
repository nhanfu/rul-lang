# Package manifest: location, registry and permissions (draft for approval)

Status: DRAFT. Example: `selfhost/design/examples/rux-package.example.toml`. Nothing reads it yet.
Format: TOML (decided by the user). Model: `package.json` of Node.js for names, versions, locations and the registry; the permission part is the Dockerfile-like role.

## 1. Sections

| Section | Meaning | Like in package.json |
|---|---|---|
| top level `name`, `version`, `language`, `entry` | identity and entry file | `name`, `version`, `main` |
| `[registries.NAME]` `url` | where versioned packages are fetched | `publishConfig.registry` |
| `[dependencies.NAME]` | where a package comes from: `path = "..."` (local) or `version` plus `registry` | `dependencies` |
| `[permissions.NAME]` | what the package may do at run time | none (Dockerfile role) |
| `[runtime]` | sandbox, base, limits, exposed streams | none (Dockerfile role) |

The root package is named `root` in `[permissions]`. It has no `[dependencies]` entry.

## 2. How the compiler resolves at build time

1. Read the manifest. Missing or unreadable file: build error.
2. For each `[dependencies.NAME]`:
   - `path`: relative to the manifest folder. The folder must contain the package's `.rux` files and its `README.md`. Missing folder: error.
   - `version` plus `registry`: look up the name in the named registry, at the exact version (no ranges in this draft). Download into a cache, check the hash, then use it like a path.
3. Each dependency's name becomes the prefix of its `use` lines (see `rux-modules.md`). Two dependencies with the same name: error.
4. Check the permissions table, as written in section 3.
5. Build as now. The existing check of `caps` against the code stays.

## 3. Checks at build time (errors, not warnings)

1. Every `[dependencies.X]` has a `[permissions.X]`. A missing permissions table means no permissions, and the build stops with a note that it was missing (so the author decides, rather than the default being silent). Recommendation: error.
2. Every `[permissions.X]` names a dependency or `root`. A misspelled name is an error.
3. Each package's `caps` are a subset of `root`'s `caps` (`grant_at_most_root`).
4. Each `extern "lib"` line in the package's code names a library listed in its `ffi.allow`. This check is done by the compiler, before run time.
5. Each `use` line names a dependency. Anything else is an error.
6. Versions are exact. A package used from a registry is recorded with its hash in a lock file (see section 4).

## 4. Fields and what enforces each one

| Field | Meaning | Enforced today | Enforced later |
|---|---|---|---|
| `caps` | existing bitmask (`STDIO`, `FS_READ`, `FS_WRITE`, `NET`, `FFI`, `DIVERGE`, ...) | compiler and verifier check each syscall | unchanged |
| `fs.read`, `fs.write` | paths a file may be opened under | no | launcher check at run time, then a mount namespace (level 2) |
| `net.allow` | host and port | no | launcher filter (level 1 if fixed at build time, else level 2) |
| `ffi.allow` | shared libraries `extern` may name | no | compiler check at build time (section 3, item 4) |
| `runtime.sandbox` | `none` or `syscall-filter` | no | launcher builds a seccomp filter from `caps` (level 1, see master plan) |
| `runtime.limits` | memory, wall time, stack frames | no | cgroup for memory and time; `stack_frames` against `@depth` at run time |
| `runtime.base` | base image; `none` = only the program | no | level 2 |

The honest limit: the compiler checks `caps`, `ffi.allow` and the dependency graph before run time. Paths, hosts, memory and time are enforced by the operating system, so proofs stop at the launcher.

## 5. Decisions the user must make

1. Missing `[permissions.X]` for a dependency: error (recommended) or treat as no permissions with a warning?
2. Registry packages: exact versions only (recommended for this draft) or ranges like `^1.2.0`?
3. Lock file `rux.lock` with hashes: required for registry packages (recommended) or optional?
4. Registry URL: the example uses `https://registry.example.com/rux`, a placeholder. There is no registry yet. Do we build one, or only support `path` until one exists? Recommendation: `path` only until the registry is decided.
5. Who may change the manifest, and whether a review step exists in the build: not defined.
6. Runtime section in the same file (as in the example, recommended) or a separate file.
