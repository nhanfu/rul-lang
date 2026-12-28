# Package manifest: location, registry and permissions

Status: section 0 is confirmed by the user as the direction (answer (a) to question 8). Phase 1 is DONE on develop (merged through rux-primitives, 80494de1; gate `rux/check_package.sh`, 11 parts). Sections 1 to 4 are a draft. Review findings C1 to C5 of 9e8c2df8 are fixed on branch `claude/master-plan-issues` (`plan-history.md`, section 7), not merged yet. Example: `doc/design/examples/rux-package.example.toml`; phase 1 refuses its registry and binary entries.
Format: TOML (decided by the user). Model: `package.json` of Node.js for names, versions, locations and the registry; the permission part is the Dockerfile-like role.

## 0. What a package is (step 1, decided)


Today there are two mechanisms, and neither fits a package:
- A module (`use`, `rux-modules.md`): may not hold `cap`, `extern`, `export`, `data` (D-N10). It takes the capabilities of the program.
- A linked unit (`packages/http`, `tls`, `sqlite`, `ws_frame`; `rul link`, `import fn`): has its own `cap` and fixed `region` slots. It is linked by hand, outside the manifest, and nothing checks its capabilities against a grant.

Decision: **a package is a folder with its own manifest `package.toml`, built as one unit, with a declared interface.** Its interface is:
- `export` functions and `const`/`struct`/`enum` types (the same kinds a module exports, D-N7);
- its `cap` set, computed from its code and checked against the grant in the program's manifest;
- its `extern` declarations, with the library names and symbols. The functions declared there are private to the package (phase 1);
- its regions, always private, as in D-N7. `export region` and `data` are refused (phase 1).

Files: the main file of the package NAME is `PATH/NAME.rux` (phase 1). It may use modules with `use DIRECTORY.FILE`. It may not use another package (phase 1).

Capabilities: `caps` in `package.toml` is the declaration. A `cap` line in the code is allowed, and must then have the same capabilities, no more and no fewer (phase 1).

How a program uses it: `use NAME`, with `as` and the braces of D-N1 if wanted, where `NAME` is a dependency in the program's manifest. The name is not searched for in folders (no D-N2 lookup for packages).
- `use DIRECTORY.FILE` stays a module, found as in D-N2: the program's own modules and the standard library, for example `use staff.field` and `use zig.ascii`. A file below a package cannot be used this way.
- Without a manifest, the one-part `use NAME` stays a proof certificate of `packages/math` (D-N1, D-N18). With a manifest, a one-part `use` must name a dependency, so a certificate is refused there
  (phase 1, test `use_unknown/certificate`). This is D-N22 in `rux-modules.md`.
- The other rules for modules do not change. A package is a different kind and has its own rule set.

Program manifest: phase 1 reads `rux.toml` in the folder of the program. The name is a DECISION FOR THE USER (question 9 of section 5), because `rul new` already writes a `rul.toml` of another format.

Why this and not the others:
- Keep linked units (option B): two mechanisms stay, and the manifest would only list files to link. Caps still not checked per package.
- A single artifact format now (option C in full): the right end state for binaries and for the certificate metadata, but it is the largest piece of work. It is left for a later phase.

Phases:
1. A package is a folder with `package.toml`, compiled together with the program. The compiler computes each package's caps and checks them against the grant. Interface and caps are checked; no separate file yet.
2. A package is built to an artifact (object plus metadata: caps, externs, symbols, hashes). The artifact is what the manifest names and what the launcher loads.
3. A package with `isolation = "process"` runs as its own process, with the shim generated from its `extern` list. Rux packages without FFI start in process mode only when a need is shown.

`packages/http`, `tls`, `sqlite` and `ws_frame` are NOT converted in phase 1 (decided by the user). They stay linked units. The reason: they use `data`, `export region` and `import`, which packages refuse; a later conversion needs the phase 2 and 3 design first (counts with grep at bbc0a2e3: 21 `export region` in http, 4 in tls, 10 in sqlite, 4 in ws_frame).

### 0.1 What phase 1 built

The compiler (`rux/rux.rux`) reads the files; `rulc` (`rux/bootstrap.sh`) proves each package alone, as it does each module.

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
- `path` is checked as text, and since C3 of the review of 9e8c2df8 no part of it and no file read in it (package.toml, NAME.rux) may be a symbolic link (`manifest/path_link`, `manifest/file_link`). The target of a link is not read, so a link that stays inside the project is refused too. Kept strict by the user's decision of 2026-12-27. A module that the program finds through `use DIRECTORY.FILE` is not checked for links.
- A module file `DIRECTORY/FILE.rux` whose DIRECTORY is the path of a dependency is part of that package: no unit may use it as a module, the package itself included (C1; `use_unknown/in_dep_folder`, `from_program`, `own_folder`).
- A `rux.toml` that is a symbolic link to no file is refused; it is not taken as no manifest (C4; `manifest/dangling_link`).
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

## 1.1 The example

The file `doc/design/examples/rux-package.example.toml` shows the format; no build uses it. What it stands on:
- `root` is `examples/employee/employee.rux`. Its `caps` and `ffi.allow` are those of the code: `cap STDIO | FS_READ | FS_WRITE | FFI`, and three functions of `libc.so.6`.
  `fs.read` and `fs.write` are a wish of the example, not a fact of the code: the program takes the path of its file from the command line. The relative path `entry` assumes the manifest in the root of the repository;
  phase 1 wants it in the folder of the program.
- `greet` is a new small package name. It takes the place of `http`, `tls`, `sqlite` and `ws_frame`, which are not converted and whose capabilities did not match their code in the earlier example. Its code is
  `rux/tests/package/package/hello/pkgs/greet` on package-phase1: one `export fn` that writes a line, with `cap STDIO`. `employee.rux` does not use it.
- `json` (registry) and `zlib_native` (binary) do not exist. They show the format of later phases; phase 1 refuses `version`, `registry` and `kind`. The hash with only zeros is a placeholder.

## 2. How the compiler resolves at build time

1. Read the manifest. Missing or unreadable file: build error.
2. For each `[dependencies.NAME]`:
   - `path`: relative to the manifest folder. The folder must contain `package.toml`, the package's `.rux` files and its `README.md`. (Phase 1 checks `package.toml` and the main file, not `README.md`.) Missing folder: error.
   - `version` plus `registry`: look up the name in the named registry, at the exact version (no ranges in this draft). Download into a cache, check the hash, then use it like a path.
3. Each dependency's name is the name in `use NAME` (section 0). Two dependencies with the same name: error.
4. Check the permissions table, as written in section 3.
5. Build as now. The existing check of `caps` against the code stays.

## 2.1 Local packages

A `path` dependency is resolved only as written in the manifest. There is no search in other folders, so a name cannot silently point to a different package (this is stricter than Node.js, which searches `node_modules` upward).
- `path` is relative to the manifest folder. It must not leave the project folder (no `..` above it), unless the user names the path in the manifest, and the build prints the absolute path it used.
- The folder must hold `package.toml` and `.rux` files, and its `README.md` states its permissions in words.
- Build cache: a local package is compiled with the project; there is no separate install step.

## 2.2 Precompiled binary packages

A binary (for example `libzlib_native.so`) is code the compiler cannot read. So it cannot be checked like `.rux` code, and its `caps` cannot be verified. The rule proposed here:

1. A binary is always treated as foreign code: its only capability is `FFI`. Declaring any other capability is a build error.
2. The manifest must name the file, its SHA-256 hash (checked before loading; a different file is an error), and the symbols the Rux code calls.
3. `ffi.allow` lists the shared libraries it may load; the binary's own dependencies must appear there too.
4. The program only sees the declared symbols; their signatures come from the `extern` lines in the Rux code (compiler-checked).
5. At run time the launcher applies the syscall filter (level 1, defined in section 4) to the whole process, since the compiler cannot see what the binary does with syscalls.
6. A proof covers only the Rux side of the call (its contract and its arguments). It does not cover what the binary returns. The proof ends at the `extern` boundary.

Answer to the question "should a binary be built as FFI only?": yes. It is the only honest reading. The compiler and the proofs cannot see inside a binary, so the only thing that can be checked is its declared contract, and the sandbox is the only enforcement. Anything more (for example, claiming `FS_READ` for it) would be a claim with nothing behind it.

Trade-off: a binary package with `FFI` is also the way to use an existing C library, so it needs the same care as `tls` today.

## 2.3 Isolation mode: set in the manifest, per package

Each `[permissions.X]` has `isolation`, one of:
- `inprocess`: the package's code runs in the same process as the root. Cheapest and fastest; calls are plain function calls.
- `process`: the package runs in its own OS process, with its own syscall filter (level 1), its own memory limit, and its own `fs` and `net` scope (level 2). Data crosses by a pipe, with the types of the `extern` signatures.

What is guaranteed, per case (this answers the main question):

| Package kind | `inprocess` | `process` |
|---|---|---|
| Rux source, no FFI | Guaranteed at build time by the compiler's check of `caps`. The run-time filter is the same process filter as the root's, so it adds nothing for this package. | Guaranteed the same way, and the run-time filter is now its own. |
| Rux source with FFI (for example `tls` today) | Not guaranteed: the foreign library runs in the root's address space and can read the root's memory and make any syscall the root's filter allows. | Guaranteed for syscalls by its own filter (level 1), and for files only with its own mount namespace (level 2). Memory of the root is not reachable (separate address space). |
| Precompiled binary | Not guaranteed at all: it can read and write the whole process, and its syscalls are not separated from the root's. Not allowed by default. | Guaranteed for syscalls by its own filter (level 1), and for files only with its own mount namespace (level 2). Memory is not shared. Not guaranteed that it computes the right answer. |

Why in-process cannot give per-package permissions: a syscall filter applies to a whole process. If the root and a binary share one process, the filter must allow the union of their needs, so the binary can do anything the root can do. Only a separate process gives a separate filter.

Rules proposed:
1. A binary dependency must use `process`. `inprocess` is an error unless the manifest says `trust = "unsafe-inprocess"`, which the build prints as a warning every time.
2. A Rux package with FFI defaults to `process`. `inprocess` needs the same `trust` flag.
3. A pure Rux package (no FFI) may use `inprocess`; the compiler's check is then the guarantee.
4. `[runtime] default_isolation` gives the default for pure Rux packages that do not say. It never applies to a package with FFI or to a binary: they always need `process`, whatever the default is, unless rule 1 or 2 is met by the `trust` flag.

Limits of `process` mode, to state honestly in the proof report:
- The filter restricts system calls and their numbers. It does not restrict the arguments of `connect` (a pointer). So `net.allow` by host name needs a network namespace or a proxy the root controls. Until one of these exists, `net.allow` for a `process` package is enforced only by the launcher's proxy.
- Pipes and shared data are the only way in and out. A bug in the data format of the pipe is outside the proof.
- Time and memory limits are the operating system's (cgroup), not the proof's.

## 3. Checks at build time (errors, not warnings)

1. Every `[dependencies.X]` has a `[permissions.X]`. A missing permissions table means no permissions, and the build stops with a note that it was missing (so the author decides, rather than the default being silent). Recommendation: error.
2. Every `[permissions.X]` names a dependency or `root`. A misspelled name is an error.
3. Each package's `caps` are a subset of `root`'s `caps` (`grant_at_most_root`).
4. Each `extern "lib"` line in the package's code names a library listed in its `ffi.allow`. This check is done by the compiler, before run time.
5. Each one-part `use NAME` names a dependency. Anything else is an error. `use DIRECTORY.FILE` stays a module (D-N2).
6. A binary dependency (`kind = "binary"`) has `sha256`, `file` and `symbols`, and only the `FFI` capability; its hash is checked before it is loaded.
7. Versions are exact. A package used from a registry is recorded with its hash in a lock file (see section 4).

## 4. Fields and what enforces each one

The sandbox has two levels:
- Level 1: a syscall filter (seccomp, the filter of Linux for system calls) built from `caps`. It restricts which system calls a process makes. It cannot restrict paths or hosts, because it cannot read the text or the address that a pointer names.
- Level 2: level 1, and also a mount namespace that shows only the paths of `fs.read` and `fs.write`, and an empty network namespace with a proxy for `net.allow`.

Neither level is built, and neither has a plan with phases yet.

| Field | Meaning | Enforced today | Enforced later |
|---|---|---|---|
| `caps` | existing bitmask (`STDIO`, `FS_READ`, `FS_WRITE`, `NET`, `FFI`, `DIVERGE`, ...) | compiler and verifier check each syscall, for the whole program | per package, by the compiler (phase 1) |
| `fs.read`, `fs.write` | paths a file may be opened under | no | mount namespace (level 2) |
| `net.allow` | host and port | no | empty network and a proxy (level 2) |
| `ffi.allow` | shared libraries `extern` may name (also a binary's own libraries) | no | compiler check of the library name at build time (section 3, item 4; phase 1). It does not bind a symbol to its library: A8 in section 6 |
| `runtime.sandbox` | `none` or `syscall-filter` | no | launcher builds a seccomp filter from `caps` (level 1) |
| `runtime.limits` | memory, wall time, stack frames | no | cgroup for memory and time; `stack_frames` against `@depth` at run time |
| `runtime.base` | base image; `none` = only the program | no | level 2 |

The honest limit: the compiler checks `caps`, `ffi.allow` and the dependency graph before run time. Paths, hosts, memory and time are enforced by the operating system, so proofs stop at the launcher.

## 5. Decisions the user must make

Questions 1 to 6 were decided by the user on 2026-12-27, each as recommended (`plan-history.md`, section 1.4 step 3). They hold for phases 2 and 3; phase 1 already refuses a dependency without `[permissions]` and every registry entry.

1. DECIDED by the user on 2026-12-27, as recommended: a missing `[permissions.X]` for a dependency is an error. Missing `[permissions.X]` for a dependency: error (recommended) or treat as no permissions with a warning?
2. DECIDED by the user on 2026-12-27, as recommended: versions are exact, no ranges. Registry packages: exact versions only (recommended for this draft) or ranges like `^1.2.0`?
3. DECIDED by the user on 2026-12-27, as recommended (wording of master plan 1.4): `rux.lock` is required when a dependency has a version, and optional for a `path` dependency. Lock file `rux.lock` with hashes: required for registry packages (recommended) or optional?
4. DECIDED by the user on 2026-12-27, as recommended: no registry yet, only `path` and local artifacts. Registry URL: the example uses `https://registry.example.com/rux`, a placeholder. There is no registry yet. Do we build one, or only support `path` until one exists? Recommendation: `path` only until the registry is decided.
5. DECIDED by the user on 2026-12-27, as recommended for the flag: `unsafe-inprocess` is forbidden in the first version (the isolation default itself is still part of the phase 3 design). Isolation default: `process` for every package with FFI or a binary, `inprocess` for pure Rux (recommended). The `trust = "unsafe-inprocess"` flag: keep it, or forbid it?
6. DECIDED by the user on 2026-12-27, as recommended: the manifest is part of the source; a change to its permissions is reviewed like any other change, and a build never raises a permission. Who may change the manifest, and whether a review step exists in the build: not defined before.
7. Runtime section in the same file (as in the example, recommended) or a separate file.
8. DECIDED by the user, answer (a): section 0 is confirmed as the direction. The evidence is in U1 of `plan-history.md`, section 1.2. Options: (a) confirm section 0 and keep sections 1 to 4 as a draft; (b) approve the whole document;
   (c) not approved, and package-phase1 is not merged. Recommendation: (a).
9. DECIDED by the user, answer (a): the name of the program manifest is `rux.toml`. Options: (a) `rux.toml`, which phase 1 reads; (b) `rul.toml`, which `rul new` already writes for Rul projects with a `[project]` table and other keys.
   Recommendation: (a), so that one name does not stand for two formats. Confirm it with the report of phase 1.

Decided by the user since the first draft: the existing packages are not converted for now (section 0). Recommended by the assistant and accepted by the user with it: keep them as linked units. They use `data`, `export region` and `import`, which packages refuse; converting them needs the phase 2 and 3 design first.

## 6. Open points of the earlier review

The review of the first draft (`review-package.out`, outside the repository) ended with "not ready for approval". Its points A1 to A16, B1 to B15 and D1 to D15 are sorted here. "Phase 1" means on package-phase1 at 1f6326dc, not merged.

Answered in this document or by phase 1:

| Point | Answer |
|---|---|
| A1, A2 | section 0: a package is its own kind and may hold `cap`, `export fn` and `extern` |
| A3, A4, A5, B15 | the example and section 2.3, rule 4; `use DIRECTORY.FILE` stays allowed |
| A6 | packages are not searched for in folders (phase 1) |
| A7, B13 in part | phase 1 refuses a path that is absolute or has `..`, and a symbolic link in the path or in the files read from it (C3). The text of section 2.1 is weaker: its exception holds for every path |
| A10, A11 | the two levels in section 4, and the table of section 2.3 |
| A13 | the format is TOML everywhere |
| A14 | capabilities per package are computed from the code (phase 1) |
| B4, D5 in part | phase 1 refuses a package that uses another package. Rules for packages that depend on packages are not written |
| D1 in part | an unknown key is an error (phase 1). A version number of the format is missing |

Open:

| Point | What is open |
|---|---|
| A8, B1 | `ffi.allow` names libraries only. A package that may load `libz.so.1` can declare `extern "libz.so.1" fn system`, and the loader takes `system` from libc. It needs an allow list of (library, symbol) and a check that the library has the symbol |
| A9, B9, D6, D8, D9 | binaries: how the loader finds the file, which file is hashed and which is loaded, the hashes of its own libraries, how a hash is updated, one file per platform, who writes the `extern` lines |
| A12, B11, D10 | process mode: section 2.3 says a pipe; the brief of the review names a socket pair with whole messages (`SOCK_SEQPACKET`), copied buffers and no raw pointers. Also open: the length of an answer, pointers held as `i64`, access through `/proc`, inherited files, a child that stops, large messages, callbacks |
| A15 | process mode for a Rux package without `extern`: no form for its calls and shared data |
| A16 | section 3 mixes checks at build time with the hash check before loading |
| B2, B3 | a foreign library in the process of the root can read and write all its memory and take over symbols. This holds for `libc.so.6` in `employee.rux` too |
| B5, B6, B7, B10 | `fs.*` and `net.allow` are read and enforced by nothing (phase 1 warns). Files opened by the root can be used by a package. A program started without the launcher has no sandbox. A filter set before the loader runs must let it open files |
| B8 | a program with `FS_WRITE` can change the manifest, the lock file or a binary for the next run |
| B12, D4 | a package with the name of a module or a library, and the reach of `impl` |
| B14 | whether a build with a manifest accepts `--no-kernel`, `--dev`, `--shared` and `--allow-unverified` |
| D2, D3 | the meaning of `FS_READ` without `fs.read`, and the folder that `data/` starts from |
| D7 | the format and the place of `rux.lock` |
| D11, D12, D13, D14 | limits per package or per program, fields missing in the tables of sections 1 and 4, the system calls for each capability, and platforms other than Linux x86-64 |
| D15 | the example still shows a registry package, although question 4 of section 5 recommends `path` only |
