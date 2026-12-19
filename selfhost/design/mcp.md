# WP-mcp: design for the Rul MCP server

Status: in progress (track m8b-mcp). Done: step 0 (goldens), step 1 (stdio envelope), step 2 (list methods,
`resources/read`, `prompts/get`), step 3 (JSON scanner and escapes), T1 `rul_isa_reference`, T11 `rul_cas_intrinsics`.
Also done: T2, T3, T4, T5, T6, T7, T8, T9, T10, T12, step 4 (path confinement, D-2).
All 12 tools are ported. Rul code: `selfhost/mcp/` (sources `src/*.rul`, generated `mcp.rul`).
Check: `selfhost/mcp/check_mcp.sh`. Source of truth: the Rust server at base commit `af189e5`.

Sources read: `src/mcp.rs` (3,233 lines), `src/mcp_catalog.rs` (1,514), `src/bin/rul_mcp.rs` (37),
and `src/issue_report.rs` only for the `rul_report_issue` contract (WP-issue owns it).

**UNKNOWN** marks anything not verified in this pass. Field names are copied from source where shown.

---

## 1. Transport

- **stdio, newline-delimited JSON-RPC 2.0.** One request per line on stdin, one response per line on
  stdout, flushed after each. No HTTP, SSE, Content-Length framing, or batch arrays (**UNKNOWN** what a
  batch returns, U-9).
- Blank lines and notifications (`notifications/initialized`, `initialized`) produce no output.
  Lines over `MAX_MCP_LINE_BYTES` (1,048,576) return `-32600` with id `null`, checked after the whole
  line is read (R-3). A stdin or stdout error ends the loop.
- Stateless except `workspace_root: Option<PathBuf>`. Single-threaded.
- Response id: a string id is re-emitted through `escape_json_string`; an integer or `null` is copied
  verbatim; any other type becomes `null` (`extract_json_id`, mcp.rs:2931).

### 1.1 Methods

| Method | Result |
|---|---|
| `initialize` | `protocolVersion` "2024-11-05"; `capabilities` {tools, resources, prompts}; `serverInfo` {name "rul-mcp", version from Cargo}; `instructions` (`MCP_INITIALIZE_INSTRUCTIONS`) |
| `ping` | `{}` |
| `resources/list`, `resources/templates/list` | section 3 |
| `resources/read` | params `uri`; result `contents[0]` = {uri, mimeType, text} |
| `prompts/list`, `prompts/get` | section 3; `get` takes `name` and optional `arguments.goal` |
| `tools/list` | section 2 |
| `tools/call` | params `name`, `arguments`; result is an MCP tool result (1.2) |
| other | `-32601` "Unsupported JSON-RPC method" |

Error codes: `-32600` (no `method`, or oversize line), `-32601` (unknown method), `-32602` (missing
`uri`, `name`, or tool `name`), `-32002` (unknown resource URI).

**UNKNOWN:** the Rust `version` value in `initialize` is a Cargo build value. Rul needs its own constant
and a choice of version string.

### 1.2 Tool result envelope

Success: `{content:[{type:"text", text}], isError:false}`; failure: `isError:true`, with plain text or a
JSON error object. Unknown tool: `Unknown Rul MCP tool: <name>` (`build_tool_call_response`, U-12).

---

## 2. Tools (12)

**Implemented in Rul: T11 only** (`rul_cas_intrinsics`). Every other tool name is refused with exit 4 and
one `ERR unsupported` line (not the Rust `Unknown Rul MCP tool` text; see section 12).

Schemas are from `tools_list_json()` (mcp.rs:2848). "Req" = in the schema's `required` list.
Enum values are exact. Unless noted, all fields are strings.

**T1 `rul_isa_reference`** (no required fields)
- Inputs: `topic` (enum: isa_card, headers, columnar, structured, ownership_dispatch, syscalls_net,
  tasks_ffi, linking, diagnostics, stdlib_catalog, examples, overview, quickstart, intro, summary, all);
  `opcode` (case-insensitive filter); `stdlib_module` (enum: vec, string, str_buf, hashmap, io, http,
  sqlite, sqlite_stmt, slab, json_tape, http_client, ws_frame, tls, hex, base64, sha256);
  `include_source` (bool, default false).
- Output: text (Markdown slice, with a "Resource URI" line). Output keys: **UNKNOWN**.

**T2 `rul_assemble_and_verify`** (no required fields)
- Inputs: `rul_source` | `rul_path` (exactly one); `mode` (executable|module|shared, default executable);
  `format` (text|json, default text); `output_rl_path`; `include_rl_hex` (bool); `perf_hints` (bool).
- JSON ok: `status` "VERIFIED_OK", `mode`, `rl_binary_bytes`, `assemble_ns`, `verify_ns`, `node_count`,
  `fusion_groups`, `output_shape`, `output_elem`, `zero_runtime_bounds_checks`, `ffi_import_count`,
  `static_cost` (object: `worst_case_steps`, `max_call_depth`, `max_stack_units`, `max_stack_bytes`,
  `max_region_bytes`; or null), `diagnostic` (null), `output_rl_path` (when given), `rl_hex_omitted`,
  `rl_hex` (when included), `perf_hints` (when requested).
- JSON error: `status` "error", `mode`, `error`, `diagnostic`, `line_snippet`.
- Text ok: lines including `VERIFY_NS: <n>` and a disassembly audit. Other fields: **UNKNOWN**.

**T3 `rul_diagnose_and_repair_hint`**
- Inputs: `rul_source` | `rul_path` (exactly one; `rl_path` and `rl_hex` are rejected); `mode`.
- Output: always JSON, same ok and error shapes as T2. The diagnostic object comes from `diagnostics.rs`
  (keys **UNKNOWN**).

**T4 `rul_link_modules`** (no required fields)
- Inputs: `module_paths` (string array) and/or `modules` (string array of inline sources), 1..=256 total;
  `stdlib` (string array, max 32); `entry` (string); `shared` (bool; mutually exclusive with `entry`);
  `cap` (string, parsed by `parse_cap_mask`); `format` (json|text, default json);
  `include_linked_rul` (bool; default inlines when node count <= 4096); `output_rl_path`.
- JSON ok: `status` "LINKED_OK", `capability_mask` (hex string), `capability_symbolic`, `graph_hash`,
  `rl_binary_bytes`, `link_ns`, `module_count`, `stdlib_modules`, `func_count`, `region_count`,
  `const_data_bytes`, `node_count`, `fusion_groups`, `output_shape`, `output_elem`,
  `zero_runtime_bounds_checks`, `ffi_import_count`, `static_cost`, `output_rl_path` (or null),
  `linked_rul_included` (bool), `linked_rul` (string or null).
- JSON error: `status` "error", `module_index` (int or null), `error`, `diagnostic`, `line_snippet`.

**T5 `rul_decompile_and_inspect`** (no required fields)
- Inputs: exactly one of `rl_hex`, `rl_path`, `rul_source`, `rul_path`; `mode` (decompile|inspect,
  default decompile); `verify_mode` (default executable); `format` (text|json|compact_rul);
  `compact` (bool; forced true by `compact_rul`).
- JSON ok: `status` ("DECOMPILED_OK" or "INSPECTED_OK"), `mode`,
  `verify_mode`, `verified`, `graph_hash`, `rl_binary_bytes`, `capability_mask`,
  `capability_symbolic`, `arena_count`, `proof_count`, `node_count`, `const_data_bytes`,
  `ffi_import_count`, `output_shape`, `output_elem`, `static_cost`, `diagnostic`, `rul_source`,
  `disassembly`. Every key appears in both modes: decompile fills `rul_source` and sets
  `disassembly` null, inspect the other way round. A program that fails verification is still
  decompiled or inspected: `verified` false, `output_shape`, `output_elem` and `static_cost` null,
  `diagnostic` the verify error object.
- JSON error: `status` "error", `mode`, `verify_mode`, `error`, `diagnostic`, `line_snippet`.

**T6 `rul_lint_and_optimize`** (no required fields)
- Inputs: exactly one of `rul_path`, `rul_source`, `rl_path`, `rl_hex`; `mode`; `output_rl_path`;
  `output_rul_path` (confined, section 4); `emit_compact_rul` (bool, default true); `optimize` (bool,
  default false).
- JSON: `status` "LINT_OK", `applied`, `output_rl_path`, `output_rul_path`, `emit_compact_rul`,
  `rl_binary_bytes`, `output_rul_bytes`, `original_nodes`, `optimized_nodes`, `pooled_constants`,
  `eliminated_dead_nodes`, `sunk_branch_cmps`, `optimize_ns`, plus the lint report fields of
  `LintReport::to_json` (`optimizer.rs`; ported in `selfhost/opt/parts/8_lint.rul`, `opt --lint`).

**T7 `rul_test_differential`** (no required fields). **Status: implemented** (`src/l_t7.rul` with the T10 body,
driver `rul run --mcp-diff`, `cli/8_smcpd.rul`).
- Inputs: one program source; `sample_size` (integer); `stdin_utf8` (max 256 KiB); `stdin_hex` (max
  256 KiB decoded); `args` (string array, max 64 items and 64 KiB total).
- Behaviour: runs Tier 0 (`execute_tier0_with_io`), builds a native AOT executable into the temp dir
  (`rul_mcp_diff_<pid>_<seq><ext>`), runs it, deletes it, and compares output bits. Output: text. A
  structured program: `STATUS: DIFFERENTIAL_EQUIVALENCE_PASS`, `MODE: STRUCTURED_{SCALAR,IO,SYSEXIT}_TIER0_VS_ELF64_AOT`,
  `OUTPUT:` (not for SysExit), `EXIT_CODE:`, `STDIN_BYTES:`, `STDOUT_BYTES:` with UTF-8 (256 bytes, lossy,
  JSON-escaped) and hex (64 bytes) previews, `STDERR_*` the same, `TIER0_INTERPRETER: exec_ns= alloc_bytes=`
  (not for SysExit), `AOT_ELF64: elf_bytes= codegen_ns=`. A columnar program: `STATUS:`, `DATA_SOURCE:`,
  `OUTPUT: Scalar(..)`, `TIER0_INTERPRETER`, `TIER1_STENCIL` and `TIER2_FUSED: exec_ns= alloc_bytes= elements=
  bw_gbps= reward=`. Errors: `TIER<n>_EXEC_ERROR: {ExecError:?}`, `AOT_EXEC_ERROR: {AotError:?}`,
  `AOT_EQUIVALENCE_ERROR (<what>): ...`, `DIFFERENTIAL_FORBIDDEN_CAPABILITY: ...` (FS_WRITE, NET, CLOCK, FFI).

**T8 `rul_autotune_schedule`** (no required fields). **Status: implemented** (`src/l_t10.rul`, shared with T10).
- Inputs: one program source; `sample_size`.
- Output: text. `STATUS: AUTOTUNE_COMPLETE`, `DATA_SOURCE:` (ends "schedule ranking may differ on real data"),
  `WINNING_SCHEDULE: policy=<Debug> fusion_group=<n>`, `WINNING_TELEMETRY: exec_ns= alloc_bytes= reward={:.3}`,
  `CANDIDATES:` with four `  - policy= fg= exec_ns= alloc_bytes= reward=` lines, `--- OPTIMIZED_RUL ---` and
  `program_to_rul` of the tuned program. Errors begin `AUTOTUNE_ERROR:` (`{ExecError:?}`).

**T9 `rul_compile_standalone`** (no required fields). **Status: implemented** (`src/l_t9.rul`, the body is
`t10b` with `W_T8` 3).
- Inputs: one program source; `output_path` (raw; default under temp dir: `rul_mcp_standalone.elf|.macho|.exe`
  or `librul_mcp_shared.so|.dylib`, `rul_mcp_shared.dll`); `shared` (bool); `header_path` (requires
  `shared: true`); `target` (`host` in any case is x86_64; else `AotTarget::parse`, any case: x86_64, amd64,
  x86_64-linux; aarch64, arm64, aarch64-linux; aarch64-macos, arm64-macos, aarch64-apple-darwin, macos-arm64;
  x86_64-windows, win64, windows-x86_64, x86_64-pc-windows-msvc, x86_64-pc-windows-gnu; a target that is not
  a string is ignored).
- Error order (Rust): the input, the `shared` boolean, the target, the header without `shared`, then (shared)
  `create_dir_all` of the library's directory, the verifier, the library, `create_dir_all` of the header's
  directory, the header. An executable's directory is not made: a missing one is
  `AOT_COMPILE_ERROR: Io(Os { code: 2, kind: NotFound, ... })`.
- Output (executable): text lines `STATUS: AOT_ELF64_COMPILED`, `TARGET`, `EXECUTABLE_PATH` (raw path),
  `ELF_BYTES`, `MACHINE_CODE_BYTES`, `SIMD_VECTORIZED`, `VERIFY_NS`, `CODEGEN_NS`, `TOTAL_COMPILE_NS`.
  Shared library: `STATUS: AOT_ELF64_SHARED_COMPILED`, `TARGET`, `LIBRARY_PATH`, then `HEADER_PATH` and
  `HEADER_BYTES` when there is a header, `EXPORTS`, then the same five lines. `ELF_BYTES` is the file size;
  `MACHINE_CODE_BYTES` is read from the file: ELF `.text` size (without section headers, the executable
  PT_LOAD's file size minus the ELF and program headers when it starts at offset 0), PE `.text` VirtualSize,
  Mach-O `__text` size. That definition gives the Rust numbers on every target.
- In the port, the server runs `rul build T/r.rl -o <path> [--shared] [--header <path>] --target <t>
  --mcp-output`; the driver prints the lines after the path lines (`HEADER_BYTES` on).
- Divergences: the bytes of the file are this port's (`ELF_BYTES`, `MACHINE_CODE_BYTES` and the timings are
  0 in the goldens; the header is byte-for-byte Rust's); a `.dll` (`shared` with `x86_64-windows`) and a
  program shape the backends do not build are refused (exit 4); D-2 confines a given `output_path` and
  `header_path` (section 4.4). Goldens: `t9_src` (21), `wp-mcp-ws/w_t9_out` (11, writes; `tree.sh` lists
  native files without a hash) and `wp-mcp-ws/hand_w_t9_out` (12, the D-2 errors).

**T10 `rul_trace`** (no required fields). **Status: implemented** (`src/l_t10.rul`).
- Inputs: one program source; `sample_size`.
- Output: text. `STATUS:` and `DATA_SOURCE:` lines, then the `OUTPUT:` line and the table, which the CLI
  prints with `rul trace --mcp-output` (the flag only adds the `OUTPUT:` line). Errors begin `TRACE_ERROR:`.

**T11 `rul_cas_intrinsics`** (no inputs). **Status: implemented.** Exact name match only; arguments are ignored (as in Rust).
- Output: text listing `builtin_intrinsics()` (`cas.rs`). The result object is static data taken from the oracle golden
  `selfhost/golden/mcp/t11_cas.out` (section 12, D-6).

**T12 `rul_report_issue`** (required: `category`, `title`, `summary`)
- Inputs: `category` (enum: differential_mismatch, aot_codegen_error, linker_internal_error,
  roundtrip_mismatch, stdlib_bug, project_runtime_error, project_test_failure, project_logic_bug);
  `title` (max 200 chars); `summary`; `action` (preview|submit); `target` (auto|rul_upstream|
  current_project); `repo`; `project_dir`; `expected`; `actual`; `diagnostic_or_log`; at most one of
  `rul_source`/`rul_path`/`rl_path`/`rl_hex`; `confirm_token`; `user_confirmed` (bool);
  `allow_duplicate` (bool).
- Output: JSON; keys seen in source: `status`, `message`, `confirm_token` (rest **UNKNOWN**).
  Error codes: `INVALID_REQUEST`, plus `CONFIRMATION_REQUIRED` and `CONFIRM_TOKEN_MISMATCH` named in
  `issue_report.rs` (full list **UNKNOWN**).
- `submit` runs `gh issue create` .
- **Status: implemented** (`src/l_t12.rul`). The server checks the arguments in the order of
  `tool_report_issue` (action, target, category, title, summary, user_confirmed, allow_duplicate,
  project_dir, at most one reproducer), reads `rul_path` with 4.2 (32768-byte limit, `RUL_LOAD_ERROR`),
  confines `project_dir` and `rl_path` (D-2), writes `rl_path`/`rl_hex` bytes to `T/q.rl`, and hands the
  rest to the sibling `report_issue` (the WP-issue port, `selfhost/issue`) run by full path with
  `--mcp-stdin` (D-1). That mode reads one binary request on stdin (15 length-prefixed slots: the text
  fields, the reproducer, a deferred load error, the display path, and the flags) and prints the same JSON
  as `rul report-issue --json`: triage, duplicate check, preview, confirm token and `gh issue create` are
  the CLI port's code. The answer is that JSON with `isError` from its exit status (1 = error).
- Errors before the hand-over are `{"status":"INVALID_REQUEST","error":...}`. An `rl_path` load error is
  `Failed to load 'rl_path': <message>` (the `RL_LOAD_ERROR (path): ` prefix of the confined read dropped);
  a malformed image from `rl_hex` reads `Malformed 'rl_hex' binary: [code] msg`, as in Rust.
- Divergences (D-2): `rl_path` and `project_dir` must resolve inside the workspace root (Rust reads both
  as given). An escaping `project_dir` is refused at once with `PROJECT_DIR_ERROR (<path>): path escapes
  workspace root`, even when the target does not use it; one that does not exist or is not a directory is
  passed on as given, so the answer is Rust's (`REPO_RESOLUTION_FAILED` only when the target needs it).
  A relative `rl_path` and `project_dir` are taken from the root, as `rul_path` is.
- Tests: `selfhost/tests/wp-mcp-issue` (`mkenv.sh` builds the git workspace and the stub `gh`, first on
  PATH, never a real one; `NAME.gh` is the stub mode, `NAME.root` the root). Goldens `golden/mcp-issue`:
  `t12_args` (23), `t12_preview` (14), `t12_paths` (29), `t12_dups`, `t12_nogh`, `t12_badjson` and
  `t12_submit_*` (8 stub modes, 5 calls each) from the oracle; `hand_t12_d2` (7) and `hand_t12_root` (7)
  are the D-2 answers of this port.

### 2.1 Shared input rules

- Program source: exactly one of `rul_source`, `rul_path`, `rl_path`, `rl_hex`. T2 and T3 accept only
  `rul_*`. T12 accepts at most one. Error texts are in `resolve_program_input`.
- Caps: `rul_path` file <= 16 MiB; `rl_hex` decoded <= 512 KiB; link total `.rul` <= 64 MiB; link modules
  <= 256; stdlib names <= 32; args <= 64 items and 64 KiB; stdin <= 256 KiB; issue `.rul` <= 32 KiB;
  issue title <= 200 chars; issue body <= 65,536 chars. `rl_path` file limit: `MAX_RL_FILE_BYTES`
  (**UNKNOWN** value, `suite10.rs`).
- `mode`: executable | module | shared. `format`: text | json (plus `compact_rul` on T5).
- `*_ns` fields come from `Instant`. They are not deterministic; golden tests must mask them.

---

## 3. Resources and prompts

**Resources (19 fixed):**

| URI | MIME | Source |
|---|---|---|
| `rul://spec/isa-card` | text/markdown | `docs/rul_isa_card_v1.md` (compile-time include) |
| `rul://spec/diagnostics` | text/markdown | inline `DIAGNOSTICS_GUIDE_MD` |
| `rul://stdlib/catalog` | text/markdown | inline `STDLIB_CATALOG_MD` |
| `rul://stdlib/<m>` (16) | text/plain | `stdlib/<m>.rul` (compile-time include) |

The 16 modules: vec, string, str_buf, hashmap, io, http, sqlite, sqlite_stmt, slab, json_tape, http_client,
ws_frame, tls, hex, base64, sha256. Listing descriptions include each module's `cap` text.

**Resource template (1):** `rul://stdlib/{module}`, text/plain. Same lookup table; unknown module gives
`-32002`.

**Prompt (1):** `write_verified_rul_program`, optional argument `goal`. Returns the embedded onboarding
text, with `goal` appended (exact layout **UNKNOWN**).

`resources/read` text is the full embedded document. Its size is **UNKNOWN** (the ISA card and stdlib
sources are large).

---

## 4. Workspace confinement

### 4.1 Root

1. `RulMcpServer::with_workspace_root(p)` if set (the binary does not use it; it calls `new()`).
2. Else env `RUL_MCP_WORKSPACE_ROOT`, when set and not blank.
3. Else `current_dir()`.

The root is canonicalized and must be a directory (`RUL_LOAD_ERROR` or `RUL_WRITE_ERROR` otherwise).

### 4.2 Read (`resolve_confined_rul_read_path`, prefix `RUL_LOAD_ERROR`)

1. Syntax: non-empty after trim; no NUL; not ending in `/` or `\`; extension `.rul` (case-insensitive).
2. Relative paths join the canonical root; absolute paths are used as given.
3. The target must exist; symlinks are followed (canonicalize).
4. The canonical target must start with the canonical root.
5. Not a directory; canonical extension must be `.rul`.
6. Opened; must be a regular file; read with `take(max+1)`; must be valid UTF-8.

### 4.3 Write (`resolve_confined_rul_write_path`, prefix `RUL_WRITE_ERROR`)

1. Same syntax check as 4.2.
2. Parent: canonicalized if it exists. If not, walk up to the nearest existing ancestor (symlink-aware),
   check it is under the root, and rebuild from the tail segments; `..` in the tail is rejected.
3. The rebuilt parent must be under the root.
4. Target exists: a symlink must canonicalize under the root, not be a directory, and have `.rul`; a
   directory is an error; a non-regular file is an error; a regular file is allowed.
5. Target absent: allowed.
6. Write uses `write_file_with_parent_dirs` (`create_dir_all` for the parent). Check-then-write has a
   TOCTOU gap (R-1).

### 4.4 Where each rule applies

| Path input | Rule | Confined? |
|---|---|---|
| `rul_path` (T2, T3, T5-T10, T12), and link `module_paths` | 4.2 | yes |
| `output_rul_path` (T6) | 4.3 | yes |
| `rl_path` input (T5-T10, T12) | `suite10::load_rl_file(path)` directly | **NO** in Rust: no root check, no extension check. The Rul server confines it (D-2, Step 4) |
| `output_rl_path` (T2, T4, T6) | `write_file_with_parent_dirs` | **NO** in Rust. The Rul server confines it with 4.3 minus the `.rul` extension rules, prefix `RL_WRITE_ERROR` (D-2, Step 4) |
| `output_path`, `header_path` (T9) | used as given | **NO** in Rust. The Rul server confines a given path with 4.3 minus the `.rul` extension rules, prefixes `OUTPUT_WRITE_ERROR` and `HEADER_WRITE_ERROR`, file-name texts without `.rl` (D-2); the default under the temp dir is not confined |
| `project_dir` (T12) | base for `git` and `gh` | **NO** in Rust. The Rul server refuses one that escapes the root, prefix `PROJECT_DIR_ERROR` (D-2); a missing one or a file is passed on as given (see T12) |
| temp executable (T7) | `std::env::temp_dir()`, removed after | not under root |

The `v12` tests write `.rl` outputs into temp dirs, so the `.rl` and binary outputs look intentionally
unconfined. No test was read to confirm intent (**D-2**).

---

## 5. External dependencies

| Dependency | Used by | Notes |
|---|---|---|
| Rust std only | all | `#![forbid(unsafe_code)]`; no crates |
| filesystem | section 4 | canonicalize, symlink metadata, `create_dir_all`, `remove_file` (T7) |
| `temp_dir()` | T7, T9 defaults | writes native executables |
| env: `RUL_MCP_WORKSPACE_ROOT`, `PATH`, `PATHEXT` (Windows) | root, binary lookup | |
| `current_dir()` | root fallback; `project_dir` defaults to `"."` | |
| `std::process::Command` | `gh issue list`, `gh issue create`, `git` remote (T12); run native executable (T7) | **process spawn needed** (D-1) |
| `gh` CLI and GitHub | T12 `submit` and duplicate check | network only through `gh` |
| `include_str!` | ISA card and 16 stdlib sources | compile-time embedding |
| FNV-1a 64 | `confirm_token` (`issue_report.rs:1407`) | not cryptographic; fingerprint hash **UNKNOWN** |
| `cas::builtin_intrinsics` | T11 | WP-runtime |

---

## 6. Dependencies on other work packages

"UNASSIGNED" means no WP row in `selfhost/PLAN.md` covers the file.

| Capability | Rust symbols | File | Owner |
|---|---|---|---|
| Verify | `verify_program`, `verify_module`, `verify_shared_library`, `VerifiedSummary`, `VerifyDiagnostic`, `StaticCostSummary` | `verifier.rs` | WP-verify |
| `.rul` assemble | `assemble_rul`, `assemble_rul_with_node_lines`, `RulError` | `transpiler.rs` | WP-front |
| `.rul` render | `program_to_rul`, `program_to_compact_rul`, `disassemble_rl` | `transpiler.rs` | WP-front |
| `.rl` read and write | `RulProgram::from_rl_bytes`, `RulFormatError`, `CAP_*` | `bytecode.rs` | WP-front |
| `.rl` file load | `load_rl_file`, `SuiteError` | `suite10.rs` | **UNASSIGNED** (677 lines) |
| Diagnostics, JSON escape | `diagnose_*`, `StructuredDiagnostic`, `format_cap_mask_symbolic`, `escape_json_string` | `diagnostics.rs` | **UNASSIGNED** (2,295 lines) |
| Lint, optimize | `lint_program`, `LintReport`, `optimize_program_with_mode`, `OptimizeReport` | `optimizer.rs` | WP-opt |
| Link | `link_modules`, `link_shared_modules`, `LinkOptions`, `LinkReport`, `LinkError` | `linker.rs` | WP-shared |
| AOT executable | `compile_rl_to_executable(_for_target)`, `AotTarget`, `AotError` | `aot*.rs` | WP-x64, WP-arm, WP-mac, WP-win |
| AOT shared object, C header | `compile_shared_lib_elf64_for_target`, `generate_c_header` | `aot.rs` | WP-shared |
| Run AOT executable | `run_compiled_executable_with_io` | `aot.rs` | WP-x64 plus process spawn (D-1) |
| Tier 0 | `execute_tier0_with_io`, `execute_tier0_interpreter`, `Tier0IoEnv` | `engine.rs` | WP-tier0 |
| Tier 1, Tier 2 | `execute_tier1_stencil`, `execute_tier2_with_zonemap`, `ArenaZoneMap` | `engine.rs` | **UNASSIGNED** (WP-tier0 names only the interpreter) |
| Trace, autotune | `trace_program`, `format_trace_table`, `autotune_schedule` | `engine.rs` | WP-tools |
| CAS intrinsics | `builtin_intrinsics` | `cas.rs` | WP-runtime |
| Issue report | `execute_issue_report`, `redact_sensitive_text`, `redact_rul_reproducer` | `issue_report.rs` | WP-issue |

Consequences:

1. `redact_sensitive_text` from `issue_report.rs` is used by MCP path errors (`validate_raw_rul_path_syntax`).
   WP-issue must land it before MCP error text can match byte for byte.
2. `diagnostics.rs` and `suite10.rs` have no owner. Add them to a WP row before scheduling WP-mcp.

### 6.1 Work that depends on nothing

stdio loop and envelope; `initialize`, `ping`, the list methods; `resources/read` and `prompts/get`
(needs D-6); T1; path confinement, limits, and the bounded reader. T11 needs WP-runtime data.

---

## 7. Rul features needed

Checked against Sys op names in `docs/rul_isa_card_v1.md`, `stdlib/*.rul`, and `selfhost/*.rul`.

### 7.1 JSON

- The Rust server scans raw text for keys (`find_json_field_value_start`, `extract_json_string_field`,
  `extract_json_bool_field`, `extract_json_u64_field`, `extract_json_string_array_field`,
  `extract_params_slice`, `extract_arguments_slice`, `slice_json_object`). It does not parse JSON.
  **UNKNOWN:** which occurrence wins when a key appears at more than one depth (U-7).
- `stdlib/json_tape.rul` exports `json::parse`, `json::obj_find_key`, `json::arr_get`,
  `json::read_i64`, `json::unescape_str`, `json::node_*`. Fit for full JSON-RPC input is **UNKNOWN**.
- **D-3:** port the scanner exactly, or use `json_tape`. The test-side JSON reader in
  `src/v12_mcp_paths_lint_tests.rs` (lines 53-330) can serve as an oracle.
- Output escaping needs `escape_json_string`; its escape set is **UNKNOWN** (`diagnostics.rs`).

### 7.2 Strings and bytes

- Byte search, substring, ASCII trim, UTF-8 validation: `stdlib/string.rul` (`str::utf8_validate`,
  `str::eq_span`, `str::find_substr`, `str::parse_i64`, `str::fmt_i64`, `str::append_input_span`).
- Growing output buffer: `stdlib/str_buf.rul`; `io::write_all_buf` in `stdlib/io.rul`.
- Hex encode and decode: `stdlib/hex.rul`. Base64 and SHA-256 (`stdlib/sha256.rul`) are present; whether
  the MCP path needs them is **UNKNOWN**.
- Rust `trim()` is Unicode-aware; Rul trim must match at each call site (**UNKNOWN** per site).

### 7.3 File I/O gaps

Available Sys ops: `SysOpenAt`, `SysRead`, `SysWrite`, `SysClose`, `SysStat`, `SysArgc`, `SysArgv`,
`SysExit`, `SysClockGettime`, `SysCpuCount`, plus socket and epoll ops.

- **G-1 canonicalize:** no `realpath`, `readlink`, or `getcwd` op. Section 4 needs canonical paths. (D-4:
  resolved with libc through FFI)
- **G-2 mkdir:** `create_dir_all` in `write_file_with_parent_dirs`. No mkdir op. (D-5)
- **G-3 unlink:** T7 removes its temp executable. No unlink op.
- **G-4 open flags:** writes need create and truncate; whether `SysOpenAt` takes flags and mode is **UNKNOWN** (U-8).
- **G-5 environment:** `RUL_MCP_WORKSPACE_ROOT`, `PATH`, `PATHEXT`, `TMPDIR`. No getenv op. Whether
  `SysArgv` or an envp op exposes env is **UNKNOWN**.
- **G-6 metadata:** `symlink_metadata`, is_file, is_dir, size. `SysStat` exists; mode bits, size, and
  link-following behaviour are **UNKNOWN**.

### 7.4 Embedded text

The Rust server embeds 17 text files with `include_str!`. No data-embedding facility is known in Rul
(**UNKNOWN**). Recommended: a generator script (not Rust) that writes a `.rul` file of string constants
from `docs/rul_isa_card_v1.md` and `stdlib/*.rul`. Reading from the repo at runtime would break the
workspace model.

### 7.5 Stdio and processes

stdin: `SysRead(0, ...)`, split on `\n`, cap at 1 MiB at read time (R-3), and refuse with `-32600`.
stdout: `SysWrite(1, ...)` plus `\n`, looping on partial writes (**UNKNOWN** whether it returns the count;
`selfhost/asm.rul` uses it). No spawn op is in the Sys list (D-1). `SysClockGettime` serves `*_ns`.

---

## 8. Decisions and risks

| ID | Question | Why it matters |
|---|---|---|
| D-1 | **DECIDED (owner): allowed.** Spawn only a fixed allowlist (`gh`, `git`, `rul`), never through a shell; argv is an array. The MCP server runs `rul`, `asm`, `opt` and (T12) `report_issue` by full path from its own directory (readlink of /proc/self/exe), with execv: `asm` and `opt` are part of the `rul` toolchain, which runs them the same way. For T7 the server spawns only `rul`; the driver then runs the executable that its own `rul build` step wrote into its private scratch directory (by full path, the same stdin and args), as `rul run` does. | How does Rul spawn processes (gh, git, native binaries)? | T7, T9 run, T12 submit |
| D-2 | **DECIDED (owner delegated to the implementer): confine.** Every path argument (`rl_path`, `output_rl_path`, `output_path`, `header_path`, `project_dir`) is canonicalized and must stay inside `project_dir`. A failing test comes first. | Current code is inconsistent (4.4). A confining change needs a failing test first. |
| D-3 | Port the JSON scanner exactly, or use `json_tape`? | Every tool's argument handling |
| D-4 | **DECIDED: libc through FFI.** `realpath(3)` canonicalizes (as `std::fs::canonicalize`), `getcwd(3)` and `getenv(3)` give the root, `strerror(3)` and `__errno_location` give io::Error's text `<strerror> (os error N)`. Code: `selfhost/mcp/src/h_path.rul`. | Canonicalize without `realpath`/`readlink`? | Confinement (G-1) |
| D-5 | **DECIDED: keep.** Both output paths create missing parent directories as `create_dir_all` does (mkdir(2) through FFI, mode 0777 before umask), after the 4.3 checks. Code: `selfhost/mcp/src/i_write.rul`. | Keep parent directory creation? | G-2 |
| D-6 | How is embedded text generated? | 8.4 |
| R-1 | TOCTOU between check and write in 4.3 | Same as Rust; document, do not fix without a test |
| R-2 | `*_ns` fields are nondeterministic; `Instant` is the source | Golden tests mask them |
| R-3 | Rust reads a full line before checking 1 MiB | Rul caps at read time; error path differs only |
| R-4 | `initialize` version is the Cargo version | Golden output differs by design |

---

## 9. Implementation order (Rul)

Each step: failing golden or check first, then code (PLAN test rules). Oracle: the Rust `rul-mcp` binary
on the same input (a regen script may use Rust, as `selfhost/golden/regen.sh` may).

Status per step (`selfhost/mcp/check_mcp.sh`: 134 same, 0 different):

- Step 0, **partial.** Inputs `selfhost/tests/wp-mcp/*.in` (67 inputs, plus the generated oversize line from
  `oversize.sh`); goldens `selfhost/golden/mcp/*.out` from `selfhost/golden/mcp/regen.sh` (Rust oracle), for every
  method and error that steps 1-3, T1 and T11 cover: `res_read`/`res_all` (all 19 URIs), `prompts_get`/`prompts_ws`
  (goal trimming with every Unicode White_Space character), `t1_opcodes` (all 105 opcodes), `t1_stdlib` (16 modules),
  `t1_misc`, `t1_fuzz` (generated arguments), `t3_basic` and `t3_redact` (T3 `rul_source` calls), `t2_basic`
  (169 T2 calls: modes, formats, bad booleans, include_rl_hex, assemble, verify and source errors, text audit)
  and `t2_ws` (60 T2 calls with every Unicode White_Space character in and around tokens). The goldens hold 0
  for `assemble_ns` and `verify_ns` (JSON) and `ASSEMBLE_NS:`/`VERIFY_NS:` (text); regen.sh and check_mcp.sh
  normalize both the same way.
  Escape cases are in `selfhost/tests/wp-mcp` (`adv_*escape*`, `esc_fuzz*`).
- Step 1, **done.** stdio loop: whole stdin in region 0, lines split on `\n`, trim, 1 MiB check on the trimmed
  line (`-32600`, id null), blank lines skipped, notifications silent, output buffered and flushed. Errors
  `-32600` (missing method), `-32601`, `-32602` (tools/call without `name`).
- Step 2, **done.** `initialize`, `ping`, `tools/list`, `resources/list`, `resources/templates/list`,
  `prompts/list`, `resources/read` (19 URIs, `-32602` without `uri`, `-32002` for an unknown one) and `prompts/get`
  (`goal` trimmed with `str::trim`, i.e. Unicode White_Space). Data: section 12, D-6.
- Step 3, **done.** Ported from mcp.rs: `find_json_field_value_start` (depth-1 keys, string and nesting
  rules), `extract_json_id` (string, null and integer tokens), `slice_json_object`, the string-field
  extraction and `parse_escaped_json_string_with_len` (all escapes, `\uXXXX` with Rust's `from_str_radix`
  rules, surrogate pairs, U+FFFD for lone surrogates; decoded text goes to a heap region, reset per
  request). Output escaping is `escape_json_string` in full. Escape cases: `adv_*escape*` and
  `esc_fuzz1`/`esc_fuzz2` (800 generated requests) in `selfhost/tests/wp-mcp`.
- Step 4, **partial.** The read side is done (`selfhost/mcp/src/h_path.rul`): `validate_raw_rul_path_syntax`,
  `resolve_canonical_workspace_root` (RUL_MCP_WORKSPACE_ROOT when not blank after an ASCII trim, else the
  current directory), `resolve_confined_rul_read_path` (component-wise `starts_with`) and
  `read_rul_file_bounded` (16 MiB, `Utf8Error`'s exact text), with every error string. Paths go through
  `redact_sensitive_text` as Rust does. Tests: `selfhost/tests/wp-mcp-ws` (the workspace is built by
  `mkws.sh` at test time: symlinks in and out of the root, a loop, a dangling link, a directory named
  `.rul`, a FIFO, files of 16 MiB and 16 MiB + 1, invalid and truncated UTF-8) with goldens in
  `selfhost/golden/mcp-ws`; `t6_root1`..`t6_root9` set the root (missing, a subdirectory, blank, a file
  symlink, a redacted secret). One deliberate divergence: Rust opens a FIFO without O_NONBLOCK and blocks
  forever; the Rul server opens with O_NONBLOCK, sees it is not a regular file and answers
  `path must be a regular .rul file` (`hand_fifo`, written by hand). `rl_path` (T6 so far) is confined
  too, by `hp_rl`: the path is joined to the root and canonicalized, and one that resolves outside the
  root answers `RL_LOAD_ERROR (<path>): path escapes workspace root`; a root that does not resolve answers
  as for `rul_path` with the `RL_LOAD_ERROR` prefix. Inside the root every answer is Rust's
  (`RL_LOAD_ERROR (<path>): I/O error: ...`, `.rl file too large: N bytes`, the format and verify errors;
  `t6_rl_path`, 78 requests from the oracle); the divergences are written by hand (`hand_rl_out`: links and
  `..` out of the root, a FIFO, which Rust blocks on; `hand_rl_root1`/`2`: Rust ignores the root for
  `rl_path`).
  The write side (4.3) is done too (`selfhost/mcp/src/i_write.rul`, `hp_wres` and `hp_wfile`): the ancestor
  walk with lstat and realpath, the tail rebuild, the target checks (symlink in the root with `.rul`, not a
  directory, a regular file) and every error string; then the parent is created (`create_dir_all`, D-5)
  and the file written (O_CREAT|O_TRUNC, mode 0666 before umask). `output_rul_path` follows 4.3 exactly.
  `output_rl_path`, which Rust writes anywhere, goes through the same checks without the extension rules,
  with the prefix `RL_WRITE_ERROR` and `.rl` in the messages (`invalid .rl file name`, `path is a directory,
  expected a .rl file`, `target must be a regular .rl file`). One more divergence, reached only on an I/O
  failure after the checks: the parent in `Failed to create parent dir <p>` and the target in
  `Failed to write .rul file <p>` are canonical paths (Rust prints the path it was given). Tests: `w_t6_out`
  (38 requests from the oracle, in a fresh workspace each run, with a hash of every file written:
  nested new directories, links in the root, `.`, `..`, trailing slash, secret-looking names, both outputs,
  compact and canonical text) and `hand_w_t6_out` (written by hand: paths and links out of the root, a
  FIFO, which Rust blocks on, a directory, a file as parent, an empty path, a dangling link; nothing is
  written when either output is refused, because both are checked before the first write).
- Step 5, **partial.** T1 and T11 done. T1 follows `query_isa_reference`: opcode (exact case-insensitive, else
  lowercase substring), stdlib module (exact after trim, optional verbatim source), topic (trim, lowercase,
  aliases, card slices as `slice_card_section`), sections joined by `\n---\n\n`; `include_source` is checked
  first (`extract_json_bool_field`, delimiters include Unicode White_Space). Code: `selfhost/mcp/src/c_t1.rul`.
- Step 6, **partial.** T3 done (`selfhost/mcp/src/e_t3.rul`): the server does not link the assembler and
  verifier; it runs the sibling toolchain binaries (D-1 below) in a private directory `/tmp/rul-mcp-<pid>`
  (mode 0700, files O_EXCL 0600, removed after each call; `src/d_proc.rul`). `rul check --json [--module|
  --shared] T/s.rul` gives the verdict and the diagnostic; on success `asm < T/s.rul` gives the .rl size and
  `assemble_ns` (the time of that run); on a verify error `asm --lines` (new: the 1-based source line of each
  node, as `assemble_rul_with_node_lines`) gives the snippet line of the failing node. An assemble error is
  decoded, redacted with the `redact_rul_reproducer` code of report-issue (copied by gen.py from
  `selfhost/issue/parts/62_redact.rul`) and escaped again; `extract_line_snippet` is ported in full (PEM
  state, 1024-char scan, 160-char clip). `rul_path` is read as Step 4 says (T2 and T3 share `t3_src`): a
  read error is the text answer in T2's text format, else the JSON error object; goldens `t23_*` in
  `selfhost/golden/mcp-ws`.
  T2 done except two arguments (`selfhost/mcp/src/f_t2.rul`, sharing `t_args`/`t_mode`/`t_run`/`t_errjson`/
  `t_okjson` with T3): argument checks in Rust's order (mode, format, output_rl_path, include_rl_hex,
  perf_hints, source), text and JSON results, `include_rl_hex` (the .rl bytes from `asm`), the text audit
  (output of `rul inspect T/s.rul`, identical to `disassemble_rl`), and text errors with Rust's `{:?}` of
  `RulError` and `VerifyDiagnostic` (str Debug escaping; the table of code points Rust escapes as
  `\u{..}` was measured from the oracle into `selfhost/mcp/debug_escape.txt`, 906 ranges). After the verify,
  `output_rl_path` gets the .rl bytes as Step 4 says (a refused path answers as the write error: the plain
  message in text format, the error object in JSON) and `perf_hints: true` runs T6's lint (`t6_lint`) on the
  program and its source; the text format prints `OUTPUT_RL_PATH`, `RL_HEX_OMITTED` and `--- PERF_HINTS ---`
  as Rust does. Goldens: `t2_perf` (165 requests from the oracle), `w_t2_orl` (27, files included) and
  `hand_w_t2_orl` (paths out of the root and the other refusals, by hand). T2 is done.
  T6 partial (`selfhost/mcp/src/g_t6.rul`): argument checks in Rust's order (mode, output_rl_path,
  output_rul_path, emit_compact_rul, optimize, exactly one source), then the input: `rul_source` is
  verified as T3; `rl_hex` is decoded as `decode_hex_bounded` (524288 bytes) into T/r.rl and checked with
  `rul check --json T/r.rl` (a format error loses the `format error: ` prefix, as RlFormat's Display).
  The lint report: `rul decompile --compact` of the .rl gives the compact text (and `rul decompile` the
  current text when there is no source), the four `compact_rul_format` figures (chars as Unicode scalar
  values, `estimate_bpe_tokens`) are computed in the server, and `opt --lint CC KC CT KT < T/r.rl` prints
  the report. `optimize: true` runs `opt < T/r.rl` (rl_binary_bytes, optimize_ns) and `opt --json x`
  (node counts); the passes do not depend on the verify mode. `rul_path` is read as Step 4 says and then
  handled as `rul_source`; `rl_path` is read by `hp_rl` and then handled as `rl_hex`. Goldens `t6_basic`
  (34 requests), `t6_hex` (44) and the `wp-mcp-ws` set. `output_rl_path` and `output_rul_path` are written
  as Step 4 says, in Rust's order: `output_rul_path` is checked, the program optimized, the `.rl` written,
  then the `.rul` text (`rul decompile [--compact]` of the optimized bytes); the `rewrite` object reports
  both paths as given. T6 is done.

  T5 (`src/j_t5.rul`): the source is assembled (and verified in `verify_mode`) as in T2; a verify error
  does not stop it, the unverified image is decompiled or inspected and the diagnostic goes in the
  answer. `rl_hex` and `rl_path` go through T6's reader (`t6_hex`, `t6_rl`). The body is the output of
  `rul decompile [--compact]` or `rul inspect` on the image. Goldens `t5_src` (376 requests), `t5_hex`
  (170), `t5_misc` (24) and `wp-mcp-ws/t5_paths` (170). Found while porting T5 and fixed: `rul inspect`
  did not print the `C_EXPORT[i]` lines of the export table (now checked as `ExportMetadata::from_bytes`
  does, and printed only when the whole table decodes; corpus `tests/wp-tools/cexport`, 20 images).
  T4 (`src/k_t4.rul`, `rul_link_modules`): argument checks in Rust's order (format; `module_paths` and
  `modules` with the JSON-wrapped array errors and a null `module_index`; `stdlib` with the plain errors;
  `entry`, `cap`, `include_linked_rul`, `output_rl_path`, `shared`), then the module count and the cap
  (`parse_cap_mask`: hex, decimal, symbolic names with `|`/`+`, the `CAP_` prefix, u64 overflow). Each
  module is assembled into its own file in the private directory (stdlib modules first, from the embedded
  sources, then `module_paths` read as Step 4 says, then the inline sources), with the assemble errors of
  T2/T3 plus `module_index` (and ` (<path>)` / `path='<path>'` for a file). `rul link --json [--shared]
  m0.rl .. -o out.rl [--entry E] [--cap 0x..]` links them; a link error answers with the CLI's diagnostic
  and the module index found from the file label in the message (null for `has invalid export_meta` and
  duplicate C exports, as `link_error_module_index`). On success the figures come from the CLI report and
  the .rl header (graph hash, capability), `linked_rul` from `rul decompile out.rl` (default on when
  node_count <= 4096), and `output_rl_path` gets the bytes. Goldens `t4_basic` (15), `t4_args` (132:
  stdlib names, cap forms, array errors, entry/shared, link errors, both formats), `t4_long` (12: long
  directives and symbols in T2, T3 and T4), `wp-mcp-ws/t4_paths` (66: every path of the workspace, the
  16 MiB and aggregate limits), `w_t4_out` (14, files included) and `hand_w_t4_out` (20, by hand).
  Divergences: `output_rl_path`, which Rust writes anywhere, is confined as for T6 (`RL_WRITE_ERROR`,
  `hand_w_t4_out`), with a null `module_index`; more than 256 modules in all (stdlib included) is
  refused with exit 4 (Rust caps `modules` + `module_paths` at 256 and `stdlib` at 32 separately, so up to
  288 can reach its linker; the private directory names files by index and the argument list holds 300).
  The 64 MiB aggregate limit counts the bytes of each source as read, as Rust does; it was checked by hand
  with four 16 MB files (not in the goldens: 64 MB of test data).
  Found while porting T4 and fixed in the toolchain: the assembler kept at most 8000 bytes of an error
  message (region 10 capped at 8192) and `rul` at most 1 MiB of output (region 9), so a long unknown
  directive or symbol was cut short in `asm`, `rul check` and every MCP tool that assembles; both caps are
  256 MiB now and the message grows in 64 KiB steps (`t4_long`).
  T10 (`src/l_t10.rul`, `rul_trace`): one source (as T2/T3/T6), the program assembled or read, then
  `sample_size` (digits at the value start, u32, clamped to 8..1,000,000) written into every arena length of
  a copy of the image, with the graph hash recomputed (FNV-1a over arenas, frames and tagged sections, as
  `bytecode.rs`). A verify failure gives the T2 error text, with the line for a source input. The synthetic
  data (arena 0: (i%2000)+1; other arenas: (i%2000)*0.5+10) is written as `data/arena_<k>.bin` in the private
  directory, and `rul trace --mcp-output r.rl` runs there (new ffi 23 `chdir` in the child). Its stdout
  follows the `STATUS:`/`DATA_SOURCE:` lines; on exit 1 the `Error: ` line is mapped back to Rust's
  `TRACE_ERROR: {ExecError:?}` text by 12 templates (Display to Debug, f64 in Debug form). Goldens
  `t10_src` (46) and `wp-mcp-ws/t10_paths` (24); a 240-program `rl_path` corpus outside the goldens gave
  231 identical, 1 different (a clock read) and 8 refusals. Divergences: `rl_path` is confined (D-2); more
  than 2^24 sample elements in all is refused with exit 4 (Rust aborts on the allocation); a program the
  ported `rul trace` does not support (exit 2) and an error message no template covers are refused too.
  T8 (`rul_autotune_schedule`) is the T10 body (`t10b`) with `rul autotune --mcp-output r.rl` (the driver's
  Tier 2 schedule search, `cli/8_sauto.rul`; it prints WINNING_SCHEDULE .. OPTIMIZED_RUL, the tuned text being
  the decompile tool on the image with every schedule byte set to the winner) and `AUTOTUNE_ERROR: ` errors,
  with two more templates (UnsupportedInColumnarTier, and CostModelInvalid whose message is Debug-escaped).
  The test cost model `RUL_TEST_COST_MODEL` reaches the driver through the environment, as in Rust. Goldens
  `t8_src` (46) and `wp-mcp-ws/t8_paths` (24) from the oracle, with the winner, exec_ns, reward and the tuned
  schedule normalized (they depend on measured time); check_mcp.sh also runs `t8_src` under the cost model
  (every program must win SimdStream group 1 with exec_ns=100 and fg=1 pol=simd on every node) and one
  malformed model against a hand golden (`golden/mcp-cm`, the oracle predates the model). Divergence: the
  timings are those of the Rul Tier 2 process (see the `rul autotune` divergences in PLAN.md WP-tools).
  T7 (`rul_test_differential`) is the T10 body too (`t10b` with W_T8 = 2). Between resolving the program and
  the sample size, `t7_in` checks `args` (64 items, 64 KiB in all), `stdin_utf8`/`stdin_hex` (exclusive, 256
  KiB, even-length hex) with the Rust texts; the stdin bytes go to `T/i`, the child's stdin, and the driver
  runs `rul run --mcp-diff r.rl [-- <arg>...]` in T. The driver prints the whole answer (exit 0) or an error
  text of its own (exit 3); on exit 1 its stdout holds the `TIER<n>_EXEC_ERROR: ` prefix and the `Error: `
  line goes through the T10 templates. In the driver, a structured program runs the tier0 tool and the
  executable `rul build` makes in its scratch directory (removed with it), with the same stdin and args
  (D-1: the driver runs the executable it just built, by full path, with execv through `exec`); a columnar
  program runs the tier2 tool three times: `--every --interm` (Tier 0: every node, intermediate bytes of the
  interpreter), `--tier1 --interm` (Tier 1: the whole-column route of the live nodes) and plain (Tier 2).
  Goldens `t7_src` (46, the T10 programs), `t7_io` (33: stdin, args, IO, SysExit, capability and argument
  errors), `t7_big` (4 lines from `tests/wp-mcp/t7_big.sh`, the 64 KiB and 256 KiB limits) and
  `wp-mcp-ws/t7_paths` (24), with exec_ns, codegen_ns, bw_gbps, reward and elf_bytes normalized.
  Divergences: elf_bytes is the size of this port's executable (its x86-64 backend writes a larger ELF than
  Rust's, 6222 against 470 bytes for `Return 3`); the timings are those of the Rul tools; refused (exit 4):
  a structured program with arenas, a columnar result that is not an f64 scalar, and args that do not fit the
  32 KiB argument area of the server's spawn (Rust takes 64 KiB) or hold a NUL byte.
  T9: done, see section 2 (T9). T12: done, see section 2 (T12).

  Found while porting T2 and fixed in the toolchain (both are byte-for-byte with Rust now): the `.rul` lexer
  splits and trims on Unicode White_Space (U+0085, U+00A0, U+1680, U+2000-200A, U+2028, U+2029, U+202F,
  U+205F, U+3000) as `split_whitespace`/`trim` do, while const expressions and `data` hex keep ASCII whitespace
  without VT (`u8::is_ascii_whitespace`); and `rul check --json` escapes `\b`, `\f`, DEL and C1 controls as
  `escape_json_string` does.

## 12. Decisions and divergences recorded while porting (track m8b-mcp)

**D-6 (for the protocol slice, decided here):** static JSON results (`initialize`, `tools/list`,
`resources/list`, `resources/templates/list`, `prompts/list`, and the T11 result) are copied from the oracle
goldens by `selfhost/mcp/gen.py` into `data seg 0` as hex. The server version is therefore the one in the
oracle output (`1.3.1`); a version bump means regenerating the goldens and rerunning gen.py. R-4 does not
show up in the goldens. Decided for step 2: the embedded text goes into the same generated data segment, as
quoted strings, not read at run time. gen.py takes the ISA card from `docs/rul_isa_card_v1.md` and the stdlib
sources from `stdlib/*.rul` (and asserts that both equal the oracle output in `res_read`/`res_all`), and the
diagnostics guide, stdlib catalog, opcode docs, module summaries and prompt text from the goldens. It lays out
i64 tables (opcodes, modules, topics) with absolute offsets after the text. `mcp.rul` is now about 1.7 MB;
the assembler handles it in about a second. Editing a stdlib file means regenerating the goldens and rerunning gen.py.

**Rust is unchanged** in this track (no edits under `src/`). Divergences of the Rul server, with the test that
covers each one:

1. (Closed: escapes in strings are decoded as in Rust.)
2. A `tools/call` name of a tool that is not ported yet: Rust runs the tool; Rul refuses with exit 4.
   T3 with `rul_path`, or a toolchain run that fails (no sibling `rul`/`asm`, a crash, output that is not
   one JSON object), is refused the same way.
   A name that is no tool gets `Unknown Rul MCP tool: <name>` as in Rust (golden `tool_unknown`).
3. Input size: Rul pre-fills region 0 with all of stdin (cap 256 MiB) and then checks each trimmed line
   against 1 MiB. Rust checks each line as it is read. Lines up to 1 MiB behave the same (`oversize` golden).
   Total stdin above 256 MiB traps in Rul. Not tested.
4. Trimming: Rust `trim()` is Unicode-aware; Rul trims ASCII white space only (`isws`). Not tested.
5. Invalid UTF-8 on stdin: Rust's `lines()` fails and stops reading; Rul does not check. Not tested.
6. Refusals print one `ERR unsupported ...` line on stdout and exit 4. This is not a JSON-RPC error.

**Checks run outside the golden set:** a one-off differential fuzz (not committed, 3 seeds x 1500 lines of
mutated requests, Rust oracle against `mcp.rul`): 0 different, 62 refusals for tool names other than
`rul_cas_intrinsics` (divergence 2 above). The fuzz found no scanner difference.

0. **Golden corpus, no Rul code.** Record Rust responses for `initialize`, `ping`, `tools/list`,
   `resources/list`, `resources/templates/list`, `prompts/list`, `resources/read` (all 19), `prompts/get`,
   and each error code. Record a few `rul_source` tool calls. Store under `selfhost/golden/mcp/`. Mask `*_ns`.
1. **stdio loop and envelope.** Line read with 1 MiB cap, id extraction, dispatch, notifications, errors.
   Check: pipe step-0 requests and diff with goldens.
2. **Static resources and prompts** (D-6). Generated constants. Check: `resources/read` and `prompts/get`.
3. **JSON scanner and escaping** (D-3). Port each `extract_*` case, starting from the 4 tests in
   `src/v10_mcp_rc2_tests.rs` and the 6 in `src/v12_mcp_paths_lint_tests.rs`.
4. **Confinement and bounded read** (D-2, D-4, D-5). Port 4.2, 4.3, and the error strings. Tests first.
5. **T1 and T11** (T11 needs WP-runtime data).
6. **T2 and T3** (WP-front, WP-verify, `diagnostics.rs` owner).
7. **T5 and T6** (WP-front, WP-opt, WP-tools).
8. **T4** (WP-shared; D-2 for `output_rl_path`).
9. **T7, T8, T9, T10** (WP-tier0, WP-tools, per-target AOT WPs, D-1).
10. **T12** (WP-issue; D-1).

Steps 0 to 5 can run before other WPs finish, except the intrinsics data for T11.

---

## 10. Unknowns

U-1 output key sets for T5, T6, T7, T8, T10, T11, T12 (partial in section 2). U-2 `initialize`
instructions text (`mcp_catalog.rs`). U-3 `LintReport`, `OptimizeReport`, `StructuredDiagnostic`
JSON keys (`optimizer.rs`, `diagnostics.rs`). U-4 `escape_json_string` escape set. U-5
`MAX_RL_FILE_BYTES`. U-6 fingerprint hash in `issue_report.rs`. U-7 `extract_json_string_field` on
repeated or nested keys. U-8 `SysOpenAt`, `SysStat`, `SysWrite` flags and return values. U-9 batch
arrays. U-10 root precedence in tests using `with_workspace_root`. U-11 embedded text fits one string
constant each. U-12 `build_tool_call_response` content shape beyond `text`.

## 11. Recommended first step

Step 0: capture the golden corpus from the Rust binary for the methods that have no dependencies, under
`selfhost/golden/mcp/`. This needs no Rul code and fixes the byte contract before D-1 to D-6 are decided.
Settle D-2 before Step 4, because it changes what the goldens must assert.
