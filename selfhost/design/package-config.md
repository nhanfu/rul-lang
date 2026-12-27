# Package manifest: location, registry and permissions (draft for approval)

Status: phase 1 of section 0 is built; the rest is a DRAFT. Example: `selfhost/design/examples/rux-package.example.toml` (it shows the whole draft; phase 1 refuses its registry and binary entries).
Format: TOML (decided by the user). Model: `package.json` of Node.js for names, versions, locations and the registry; the permission part is the Dockerfile-like role.

## 0. What a package is (step 1, decided)

Status: phase 1 is BUILT (2026-12-27, branch `package-phase1`, not pushed). Section 0.1 says what it does, section 0.2 what is open. Gate: `selfhost/check_package.sh`, 11 parts.

Today there are two mechanisms, and neither fits a package:
- A module (`use`, `rux-modules.md`): may not hold `cap`, `extern`, `export`, `data` (D-N10). It takes the capabilities of the program.
- A linked unit (`packages/*`, `rul link`, `import fn`): has its own `cap` and fixed `region` slots. It is linked by hand, outside the manifest, and nothing checks its capabilities against a grant.

Decision: **a package is a folder with its own manifest `package.toml`, built as one unit, with a declared interface.** Its interface is:
- `export` functions and `const`/`struct`/`enum` types (the same kinds a module exports, D-N7);
- its `cap` set, computed from its code and checked against the grant in the program's manifest;
- its `extern` declarations, with the library names and symbols;
- its regions, always private, as in D-N7.

How a program uses it: `use NAME` where `NAME` is a dependency in the program's manifest. The name is not searched for in folders (no D-N2 lookup for packages). Modules keep D-N1 to D-N16 unchanged; a package is a different kind and has its own rule set.

Why this and not the others:
- Keep linked units (option B): two mechanisms stay, and the manifest would only list files to link. Caps still not checked per package.
- A single artifact format now (option C in full): the right end state for binaries and for the certificate metadata, but it is the largest piece of work. It is left for a later phase.

Phases:
1. A package is a folder with `package.toml`, compiled together with the program. The compiler computes each package's caps and checks them against the grant. Interface and caps are checked; no separate file yet.
2. A package is built to an artifact (object plus metadata: caps, externs, symbols, hashes). The artifact is what the manifest names and what the launcher loads.
3. A package with `isolation = "process"` runs as its own process, with the shim generated from its `extern` list. Rux packages without FFI start in process mode only when a need is shown.

`packages/http`, `tls`, `sqlite` and `ws_frame` are NOT converted in phase 1 (decided by the user). They stay linked units. Converting them later is an open question for the user (section 0.2).

### 0.1 What phase 1 built

The compiler (`selfhost/rux.rux`) reads the files; `rulc` (`selfhost/bootstrap.sh`) proves each package alone, as it does each module.

**The program manifest is `rux.toml`, in the folder of the program.** `rul new` writes a `rul.toml` with a `[project]` table for `.rul` programs, and nothing reads that file. Using its name would make `[project]` an unknown key, or change what `rul new` prints. `rux.toml` belongs to `.rux` programs and fits the planned `rux.lock`.
- `entry` is the name of the program file. Compiling another program of the same folder is an error, so a manifest is never skipped in silence.
- Only the folder of the program is looked at, not the folders above. A program without a `rux.toml` there is compiled exactly as before.
- Tables: top level (`name`, `version`, `entry` required, `language` optional), `[dependencies.NAME]` with `path`, `[permissions.NAME]`, `[permissions.root]` (required), `[runtime]`. An unknown or repeated key or table is an error, and so is a key of the draft that has no meaning yet (`version`, `registry`, `kind`, `file`, `sha256`, `symbols` of a dependency, `[registries.NAME]`).
- `fs.*`, `net.allow`, `isolation = "process"` and the keys of `[runtime]` are read, and each gives a warning that nothing enforces it yet.
- The format is a part of TOML: one table or key on a line, texts in double quotes without `\`, numbers, lists of texts, comments. No inline tables.

**A package** is a folder with `package.toml` and `NAME.rux`:

```
name = "greet"
version = "0.1.0"
caps = ["STDIO", "FFI"]
externs = ["libc.so.6"]
ffi.allow = ["libc.so.6"]
exports = ["hello"]
```

- `caps` and `exports` are required, `externs` and `ffi.allow` are empty when missing. `name` equals the name of the dependency. `path` is relative to the folder of `rux.toml`, without `..` and not absolute.
- `NAME.rux` holds what a module holds, and `cap`, `export fn` and `extern`. The other kinds (`entry`, `data`, `import`, `export region`, ...) are refused. Regions are private and get their slot from the compiler (D-N8).
- `use NAME [as A] [{ ITEM }]` in the program. Only `export fn` functions, constants, types and traits can be reached. A package cannot use another package, and a module cannot use one. A package can use modules, found as in D-N2.
- With a manifest every one-part `use` names a package, so `use fib_bound` (a proof certificate) is an error there.
- Two files may declare the same function of the same library, with the same parameters; it is then one import.

| Rule | Error or warning | Part of `check_package.sh` |
|---|---|---|
| a dependency has a permissions table | error | `permission_missing` |
| a permissions table names a dependency or `root` | error | `permission_unknown` |
| caps of package.toml within its grant, grant within `permissions.root`, `cap` of the program within `permissions.root` | error | `grant` |
| library of an `extern` in `externs`, then `ffi.allow` of the package, then `ffi.allow` of the grant; for the program `ffi.allow` of `permissions.root` | error | `ffi` |
| the code needs no capability that package.toml does not declare | error | `cap_undeclared` |
| a one-part `use` names a dependency; no `use NAME.FILE` into a package | error | `use_unknown` |
| a declared capability is used by the code | warning | `cap_unused` |
| `exports` and the `export fn` lines are the same list; the rest is private | error | `interface` |
| form and keys of the two files | error | `manifest` |
| a package can be used, and is proved alone | | `package` |
| a program without a manifest | as before | `no_manifest` |

The capabilities of a package are computed from all functions in its file, also those the program does not reach, and from every function they call: modules and `impl` functions included. An `extern` line counts as `FFI` even without a call, because the library is loaded. An endless loop or a cycle of calls without `@depth` counts as `DIVERGE`. A `cap` line in the package is optional and must equal `caps`. When one of several capabilities is enough for a built-in (`sys_write`), any declared one of them satisfies it.

What these checks do NOT guarantee:
- `ffi.allow` limits the names of libraries, not of functions. A package that may use `libz.so.1` can declare `system` from it, and the loader finds that function in libc. With `FFI` in any part, foreign code runs in the process and can do everything the process can.
- All code runs in one process. A package with `STDIO` can write to any open file descriptor by number, and a region of a shared module is shared by all who call its functions.
- An `impl` of a package holds for the whole program (D-N7).
- `path` is checked as text. A symbolic link inside the project can lead out of it.
- A manifest does not cover units linked with `import fn` and `rul link`.
- `rulc --no-kernel`, `--dev` and `--allow-unverified` work with packages too. The rules of the table still hold, the proof does not.

### 0.2 Open

- The user's question: are `packages/http`, `tls`, `sqlite` and `ws_frame` to become packages? They hold `data`, `export region` and `import`, which a package refuses today, so this needs a decision about those kinds too.
- Phase 2: the artifact with metadata and hashes, a lock file, the registry, precompiled binaries.
- Phase 3: `isolation = "process"`, the launcher, the system call filter; only then `fs.*`, `net.allow` and `[runtime]` are enforced.
- Packages that use packages: whose grant holds then (a package must not borrow a capability by calling another package).
- Permissions for each library function, not only for each library.
- A manifest above the folder of the program, as in the example (`entry = "examples/employee/employee.rux"`).
- Proof certificates (`use fib_bound`) in a program with a manifest.
- A package of more than one file of its own.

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

## 2.1 Local packages

A `path` dependency is resolved only as written in the manifest. There is no search in other folders, so a name cannot silently point to a different package (this is stricter than Node.js, which searches `node_modules` upward).
- `path` is relative to the manifest folder. It must not leave the project folder (no `..` above it), unless the user names the path in the manifest, and the build prints the absolute path it used.
- The folder must hold `.rux` files, and its `README.md` states its permissions in words.
- Build cache: a local package is compiled with the project; there is no separate install step.

## 2.2 Precompiled binary packages

A binary (for example `libzlib_native.so`) is code the compiler cannot read. So it cannot be checked like `.rux` code, and its `caps` cannot be verified. The rule proposed here:

1. A binary is always treated as foreign code: its only capability is `FFI`. Declaring any other capability is a build error.
2. The manifest must name the file, its SHA-256 hash (checked before loading; a different file is an error), and the symbols the Rux code calls.
3. `ffi.allow` lists the shared libraries it may load; the binary's own dependencies must appear there too.
4. The program only sees the declared symbols; their signatures come from the `extern` lines in the Rux code (compiler-checked).
5. At run time the launcher applies the syscall filter (level 1) to the whole process, since the compiler cannot see what the binary does with syscalls.
6. A proof covers only the Rux side of the call (its contract and its arguments). It does not cover what the binary returns. The proof ends at the `extern` boundary.

Answer to the question "should a binary be built as FFI only?": yes. It is the only honest reading. The compiler and the proofs cannot see inside a binary, so the only thing that can be checked is its declared contract, and the sandbox is the only enforcement. Anything more (for example, claiming `FS_READ` for it) would be a claim with nothing behind it.

Trade-off: a binary package with `FFI` is also the way to use an existing C library, so it needs the same care as `tls` today.

## 2.3 Isolation mode: set in the manifest, per package

Each `[permissions.X]` has `isolation`, one of:
- `inprocess`: the package's code runs in the same process as the root. Cheapest and fastest; calls are plain function calls.
- `process`: the package runs in its own OS process, with its own syscall filter, its own memory limit, and its own `fs` and `net` scope. Data crosses by a pipe, with the types of the `extern` signatures.

What is guaranteed, per case (this answers the main question):

| Package kind | `inprocess` | `process` |
|---|---|---|
| Rux source, no FFI | Guaranteed at build time by the compiler's check of `caps`. The run-time filter is the same process filter as the root's, so it adds nothing for this package. | Guaranteed the same way, and the run-time filter is now its own. |
| Rux source with FFI (for example `tls` today) | Not guaranteed: the foreign library runs in the root's address space and can read the root's memory and make any syscall the root's filter allows. | Guaranteed for syscalls and files, by its own filter and its own scope. Memory of the root is not reachable (separate address space). |
| Precompiled binary | Not guaranteed at all: it can read and write the whole process, and its syscalls are not separated from the root's. Not allowed by default. | Guaranteed for syscalls and files by its own filter. Memory is not shared. Not guaranteed that it computes the right answer. |

Why in-process cannot give per-package permissions: a syscall filter applies to a whole process. If the root and a binary share one process, the filter must allow the union of their needs, so the binary can do anything the root can do. Only a separate process gives a separate filter.

Rules proposed:
1. A binary dependency must use `process`. `inprocess` is an error unless the manifest says `trust = "unsafe-inprocess"`, which the build prints as a warning every time.
2. A Rux package with FFI defaults to `process`. `inprocess` needs the same `trust` flag.
3. A pure Rux package (no FFI) may use `inprocess`; the compiler's check is then the guarantee.
4. `[runtime] default_isolation` gives the default for packages that do not say.

Limits of `process` mode, to state honestly in the proof report:
- The filter restricts system calls and their numbers. It does not restrict the arguments of `connect` (a pointer). So `net.allow` by host name needs a network namespace or a proxy the root controls. Until one of these exists, `net.allow` for a `process` package is enforced only by the launcher's proxy.
- Pipes and shared data are the only way in and out. A bug in the data format of the pipe is outside the proof.
- Time and memory limits are the operating system's (cgroup), not the proof's.

## 3. Checks at build time (errors, not warnings)

1. Every `[dependencies.X]` has a `[permissions.X]`. A missing permissions table means no permissions, and the build stops with a note that it was missing (so the author decides, rather than the default being silent). Recommendation: error.
2. Every `[permissions.X]` names a dependency or `root`. A misspelled name is an error.
3. Each package's `caps` are a subset of `root`'s `caps` (`grant_at_most_root`).
4. Each `extern "lib"` line in the package's code names a library listed in its `ffi.allow`. This check is done by the compiler, before run time.
5. Each `use` line names a dependency. Anything else is an error.
6. A binary dependency (`kind = "binary"`) has `sha256`, `file` and `symbols`, and only the `FFI` capability; its hash is checked before it is loaded.
7. Versions are exact. A package used from a registry is recorded with its hash in a lock file (see section 4).

## 4. Fields and what enforces each one

| Field | Meaning | Enforced today | Enforced later |
|---|---|---|---|
| `caps` | existing bitmask (`STDIO`, `FS_READ`, `FS_WRITE`, `NET`, `FFI`, `DIVERGE`, ...) | compiler and verifier check each syscall | unchanged |
| `fs.read`, `fs.write` | paths a file may be opened under | no | launcher check at run time, then a mount namespace (level 2) |
| `net.allow` | host and port | no | launcher filter (level 1 if fixed at build time, else level 2) |
| `ffi.allow` | shared libraries `extern` may name (also a binary's own libraries) | no | compiler check at build time (section 3, item 4) |
| `runtime.sandbox` | `none` or `syscall-filter` | no | launcher builds a seccomp filter from `caps` (level 1, see master plan) |
| `runtime.limits` | memory, wall time, stack frames | no | cgroup for memory and time; `stack_frames` against `@depth` at run time |
| `runtime.base` | base image; `none` = only the program | no | level 2 |

The honest limit: the compiler checks `caps`, `ffi.allow` and the dependency graph before run time. Paths, hosts, memory and time are enforced by the operating system, so proofs stop at the launcher.

## 5. Decisions the user must make

1. Missing `[permissions.X]` for a dependency: error (recommended) or treat as no permissions with a warning?
2. Registry packages: exact versions only (recommended for this draft) or ranges like `^1.2.0`?
3. Lock file `rux.lock` with hashes: required for registry packages (recommended) or optional?
4. Registry URL: the example uses `https://registry.example.com/rux`, a placeholder. There is no registry yet. Do we build one, or only support `path` until one exists? Recommendation: `path` only until the registry is decided.
5. Isolation default: `process` for every package with FFI or a binary, `inprocess` for pure Rux (recommended). The `trust = "unsafe-inprocess"` flag: keep it, or forbid it?
6. Who may change the manifest, and whether a review step exists in the build: not defined.
7. Runtime section in the same file (as in the example, recommended) or a separate file.
