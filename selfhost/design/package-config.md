# Package configuration: permissions of each package (draft for approval)

Status: DRAFT. The example file is `selfhost/design/examples/rux-package.example.json`. Nothing reads it yet.
Purpose: one file for the name and dependencies (as `package.json`) and for what each package may do at run time (as a Dockerfile). The user approves the example before any code is written.

## 1. Rules

1. Deny by default. A package that is not listed has no capabilities, no files, no network, no FFI.
2. A package gets at most what the root grants it (`grant_at_most_root`). A dependency cannot widen the root.
3. Each permission is stated twice: the capability (`caps`, the existing bitmask) and the scope (paths, hosts, libraries). A capability without a scope is allowed only when the scope is "none".
4. The file is checked before the program runs. A mismatch is a build error, not a warning.

## 2. Fields and what enforces each one

| Field | Meaning | Enforced today | Enforced later |
|---|---|---|---|
| `caps` | the existing bitmask (`STDIO`, `FS_READ`, `FS_WRITE`, `NET`, `FFI`, `DIVERGE`, ...) | the compiler and verifier check that each syscall is covered | unchanged |
| `fs.read`, `fs.write` | paths a file may be opened under | no | run-time check in the launcher, then a mount namespace (level 2) |
| `net.allow` | host and port | no | launcher filter (level 1 if the port is fixed at build time; otherwise level 2) |
| `ffi.allow` | shared libraries that `extern` may name | no | the compiler can check the `extern "..."` lines against this list at build time |
| `runtime.sandbox` | `none` or `syscall-filter` | no | the launcher builds a seccomp filter from `caps` (level 1, see master-plan) |
| `runtime.limits` | memory, wall time, stack frames | no | cgroup (memory, time); `stack_frames` matches `@depth` at run time |
| `runtime.base` | the base image (`none` = no files but the program) | no | level 2 |
| `version`, `language`, `entry` | identity and entry | no | build tool |

The honest limit: the compiler can check `caps` and `ffi.allow` before the program runs. The rest is enforced by the operating system, so the proof stops at the boundary of the launcher. This is the same boundary as in `selfhost/design/master-plan.md`, section 1.1.

## 3. Points to decide before the design is final

1. The format: JSON (as in the example) or TOML. Recommendation: JSON, because `package.json` is the model the user named.
2. Whether `fs`, `net` and `ffi` are required fields or optional with `"none"`. Recommendation: optional, with `"none"` as the default.
3. Whether `runtime` lives in the same file (as in the example) or in a separate `Rux.dockerfile`-like file. Recommendation: the same file, to keep one source for review.
4. Lock file and versions of packages: not in this draft.
5. Who may change the file: a review step in the build is not defined yet.
