# Rux coverage: every opcode, directive and proof rule

Checked by `rux/check_rux_coverage.sh`: every opcode of `rux/asm/opcodes.txt` has exactly one row; the Test column names a program in `rux/tests/rux` (`NAME`, whose lowered Rul must contain the opcode: the `rul` section of the `# case` block of `NAME.rux`, `rux-test.md` section 6, or `NAME.hand.rul`) or a corpus file (`corpus:PATH`, which must contain it and survive the rul2rux round trip). A row with `unreachable` in the Test column must give the reason in the Rux form column.

## Opcodes

| Opcode | Rux form | Test |
|---|---|---|
| ArenaInput | pipeline fn: `col(arena)` | pipeline_select |
| ConstF64 | f64 literal `2.5` | pipeline_fma_sqrt |
| ArenaSlice | pipeline fn: `slice(arena, lo, hi)` | pipeline_gather |
| ArenaMutate | pipeline fn: `store_col(arena, v)` | pipeline_mutate |
| ConstI64 | integer literal, `const NAME = N` | fntable_args |
| LocalGet | read of a `var` or `let` (asm `%x`) | brif |
| LocalSet | `x = v`, `x += v` (asm `%x = v`) | brif |
| ConstDataLen | `len(data_group)` | data_len |
| ConstDataLoad | `group[i]` on a `data` group | ffi_mix |
| Add | `a + b` | link_app |
| Sub | `a - b` | ffi_worker_safe |
| Mul | `a * b` | data_len |
| Div | `a / b` | pipeline_reduce |
| CmpGt | `a > b`, `a >= b` | pipeline_filter |
| SelectZero | pipeline fn: `select(mask, v)` | pipeline_select |
| Min | `min(a, b)` (`--target=any` outside columns) | float_builtins |
| Max | `max(a, b)` | float_builtins |
| CmpLt | `a < b` | link_lib |
| CmpEq | `a == b` | brif |
| Abs | `abs(x)` | float_builtins |
| Sqrt | `sqrt(x)` | float_builtins |
| Floor | `floor(x)` | float_builtins |
| Ceil | `ceil(x)` | float_builtins |
| Ln | `ln(x)` | float_builtins |
| Exp | `exp(x)` | float_builtins |
| FilterCompact | pipeline fn: `compact(mask, v)` | pipeline_filter |
| ReduceSum | pipeline fn: `sum(v)` | pipeline_mul2 |
| ReduceMax | pipeline fn: `max_of(v)` | pipeline_reduce |
| Gather | pipeline fn: `gather(slice, idx, lo, hi)` | pipeline_gather |
| ReduceMin | pipeline fn: `min_of(v)` | pipeline_reduce |
| MaskAnd | `a && b`; column masks `m1 & m2` | cmp |
| MaskOr | logical or of two bool values (two pipes); column masks with one pipe | cmp |
| Fma | `fma(a, b, c)` | float_builtins |
| MaskNot | `!a` | cmp |
| Cast | `i64(x)`, `u8(x)`, `f64(x)`; `i64_sat(x)` of an f64 (compares and `If`s around a Cast that cannot trap) | arith |
| BitAnd | `a & b` | brif |
| BitOr | `a` pipe `b` | sys_auto |
| BitXor | `a ^ b` | arith |
| Shl | `a << b` | arith |
| ShrU | `a >> b` | arith |
| Rem | `a % b` | switch_dense |
| RingEnqueue | pipeline fn: `ring_enqueue(x)` | pipeline_slices |
| ShrS | `a >>s b` | arith |
| CmpLtU | `a <u b` | cmp |
| RoundF32 | `f32(x)` of an `f64`, and the result of every `f32` `+ - * /` | f32_arith |
| AssertContract | pipeline fn: `assert_finite(x)` | pipeline_mul2 |
| Block | `switch`, loop frames (`while`, `loop`, `for`) | brif |
| Loop | `while`, `loop { }` | brif |
| If | `if` / `else` | link_lib |
| Else | `else` | regmove |
| End | closing brace of `fn`, `if`, loop | default_attrs |
| Br | `break`, `continue`, `switch` arms | brif |
| BrIf | `break if c`, `continue if c`, loop exit tests | brif |
| Func | `fn`, `entry fn`, `export fn` | default_attrs |
| Return | `return v` | link_lib |
| Call | `f(a, b)` | link_app |
| CallArg | calls and FFI with more than 2 arguments (emitted automatically) | sys_auto |
| BrTable | `switch` with dense cases | switch_dense |
| CallIndirect | `call table[i](args)` on a `fntable` | fntable_args |
| RegionNew | `new(r, n)` | kernel_region |
| RegionGrow | `grow(r, n)` | regmove |
| RegionLen | `len(r)` | ffi_sha |
| RegionLoad | `r[i]` | link_reg_app |
| RegionStore | `r[i] = v` | link_reg_lib |
| RegionFree | `free(r)` | decls |
| RegionLease | `lease name = r[off..off+len] { }` | ffi_sha |
| RegionEndLease | end of a `lease` block | ffi_sha |
| RegionMove | `move(src, dst)` | regmove |
| RegionDrop | `drop(r)` | chan_region |
| RegionColumn | kernel fn: `col(arena[, len])` on an f64 region; on a `bool` region `col` (maskx8), `col4` (maskx4), `col1` (maskx1, vfy rejects it) | kernel_region |
| RegionColumnStore | kernel fn: `store_col(arena[, len], v)`; on a `bool` region the lane of the last `col`, `col4` or `col1` (8 when none) | kernel_region |
| SysArgc | `sys_argc()` | x64_io |
| SysArgv | `sys_argv(i, arena, off, max)` | x64_io |
| SysOpenAt | `sys_open_at(dirfd, arena, off, len, flags, mode)` | sys_auto |
| SysRead | `sys_read(fd, arena, off, len)` | x64_io |
| SysWrite | `sys_write(fd, arena, off, len)` | x64_io |
| SysClose | `sys_close(fd)` | chan_eventfd |
| SysStat | `sys_stat`, `sys_fstat` | sys_auto |
| SysClockGettime | `sys_clock(id)` | sys_auto |
| SysExit | `sys_exit(code)` | c_export_exit |
| SysSocket | `sys_socket(d, t, p)` | net_epoll |
| SysSetsockopt | `sys_setsockopt(...)` | net_epoll |
| SysBind | `sys_bind(fd, arena, off, len)` | net_epoll |
| SysListen | `sys_listen(fd, backlog)` | net_epoll |
| SysAccept | `sys_accept(...)` | net_epoll |
| SysConnect | `sys_connect(...)` | net_epoll |
| SysGetsockname | `sys_getsockname(...)` | net_epoll |
| SysSendTo | `sys_sendto(...)` | net_epoll |
| SysRecvFrom | `sys_recvfrom(...)` | net_epoll |
| SysEpollCreate | `sys_epoll_create(flags)` | net_epoll |
| SysEpollCtl | `sys_epoll_ctl(...)` | net_epoll |
| SysEpollWait | `sys_epoll_wait(...)` | net_epoll |
| ChanSend | `send(ch, v)` | chan_region |
| ChanTrySend | `try_send(ch, v)` | chan_try |
| ChanRecv | `recv(ch)` | chan_region |
| ChanTryRecv | `try_recv(ch)` | chan_try |
| ChanRecvVal | `recv_val(ch)` | chan_try |
| ChanRecvRes | `res_recv(ch, region)` | res_chan_region |
| ChanTryRecvRes | `res_try_recv(ch, region)` | res_chan_region |
| ChanClose | `close(ch)` | chan_try |
| SysEventfd | `sys_eventfd(init, flags)` | chan_eventfd |
| ChanBindEventfd | `bind_eventfd(ch, fd)` | chan_eventfd |
| TaskSpawn | `spawn(worker, arg)` | chan_basic |
| TaskJoin | `join(h)` | chan_basic |
| TaskSelf | `task_self()` | chan_basic |
| SysCpuCount | `cpu_count()` | chan_basic |
| FfiBuf | `ro(r, off, len)`, `mut(r, off, len)` in an extern call | ffi_sha |
| FfiCall | `extern "lib" fn NAME(...)` call | ffi_worker_safe |
| FailExit | a failed `requires`, `ensures` or `invariant` (no source form of its own) | contract_nocap_fail |
| MulHiU | `mul_high_u(a, b)` | v12_wide |
| DivU | `div_u(a, b)` | v12_wide |
| RemU | `rem_u(a, b)` | v12_wide |
| LoadLE32 | `load_le32(r, i)` | v12_wide |
| LoadLE64 | `load_le64(r, i)` | v12_wide |
| LoadBE32 | `load_be32(r, i)` | v12_wide |
| RotR32 | `rotr32(x, n)` | v12_wide |
| Sha256Try | `sha256_try(h, r, at)` | sha256_try |
| StoreLE32 | `store_le32(r, i, v)` | store_le |
| StoreLE64 | `store_le64(r, i, v)` | store_le |
| VecLoad | `load_u32x4(r, i)` | wide_low |
| VecStore | `store_u32x4(r, i, v)` | wide_low |
| VecAdd | `wrapping_add(v, w)` on two `u32x4` | wide_low |
| VecXor | `v ^ w` on two `u32x4` | wide_low |
| VecRotr | `rotr32x4(v, n)` | wide_low |
| FindByte | `find_byte(r, from, to, byte)` | v12_scan |
| CountByte | `count_byte(r, from, to, byte)` | v12_scan |
| FindByte3 | `find_byte3(r, from, to, set)`, the three bytes in the low 24 bits of `set` | v12_scan |

## Directives

| Directive | Needle | Rux form | Test |
|---|---|---|---|
| local | `^local ` | `var`, `let` | switch |
| proof | `^proof [0-9]` | automatic proof lines for regions, loops, slices | showcase |
| proof auto | `^proof auto` | automatic function proofs | showcase |
| export | `^export func` | `fn`, `export fn` | showcase |
| const | `^const ` | `const NAME = N` | showcase |
| func_region_effect | `^func_region_effect` | `effects(...)` or the footprint of the declared regions | showcase |
| output | `^output ` | `entry fn` | showcase |
| cap | `^cap ` | `cap NAME` (names joined by a pipe), `cap auto` | showcase |
| ffi | `^ffi ` | `extern "lib" fn` | ffi_sha |
| import | `^import func` | `import fn` | link_app |
| arena | `^arena ` | `arena name: len N` | pipeline_select |
| chan | `^chan ` | `chan name: slot N cap C kind K` | chan_basic |
| c_export | `^c_export` | `@c_export("sym")` | c_export |
| data | `^data ` | `data group { NAME = "text" }` | showcase |
| default | `fg=1 pol=simd` | `default @fg(n) @pol(p)`: the attributes of every node of the file | pipeline_select |
| br_table | `^br_table` | `switch` | switch |
| call_table | `^call_table` | `fntable` | showcase |
| record | `^record ` | `struct Name { f: type }` | showcase |

## Proof rules (ProofRuleKind)

| Rule | Needle | Rux form | Test |
|---|---|---|---|
| slice_bounds | `rule=slice_bounds` | pipeline fn: `slice(arena, lo, hi)` | pipeline_gather |
| gather_bounds | `rule=gather_bounds` | pipeline fn: `gather(...)` | pipeline_gather |
| block_sig | `rule=block_sig` | `if c @sig(i64) { a } else { b }` as an expression (`If proof=k`, `Else a`, `$x = End b`); `f64` too | value_if |
| loop_bound | `rule=loop_bound` | `while c @bound(N)` | showcase |
| func_sig | `rule=func_sig` | every `fn` | showcase |
| region_decl | `rule=region_decl` | `arena` declaration | showcase |
| region_index_in_bounds | `rule=region_index_in_bounds` | `r[i] @bound(N)` on a load or a store (`i` a constant or `x & MASK`, `N` at most the declared `min`; vfy decides) | index_bound |
| func_region_effect | `^func_region_effect` | `effects(...)`, footprint | showcase |
| const_data_seg | `^data ` | `data` group | showcase |
| const_data_in_bounds | `rule=const_data_in_bounds` | `group[i] @bound(N)` on a `data` group (`N` at most its length) | data_bound |
| br_table_spec | `^br_table` | `switch` | switch |
| call_table | `^call_table` | `fntable` | showcase |
| chan_decl | `^chan ` | `chan` | chan_basic |
| func_proof_base | `rule=func_proof_base` | none: a linker artifact (see the table at the end) | corpus:rux/tests/conv/v11_proof_window_record_slab_tests/v11_proof_window_record_slab_tests_001.rul |

## Unreachable opcodes

None: every opcode has a Rux form.

## Rows that had only a raw form (round 3 review)

The rows whose only form was `asm { }`, an `nd_`/`op_`/`st_`/`un_` call or nothing, and what was decided for each.

| Row | Before | Decision |
|---|---|---|
| block_sig | `asm { }` | form added: `if c @sig(type) { a } else { b }` as an expression (`i64` or `f64`), tests value_if (must-fail twin: err_ifv_type with `--no-check`, vfy rejects the wrong witness). The arena window of a block proof (`target`, `lo`, `hi`) has no source construct: a `pipeline fn` has no structured control flow and Rux derives its arena versions itself |
| region_index_in_bounds | `asm { }` | form added: `r[i] @bound(N)` on loads and stores, test index_bound; must-fail twins verr_index_wide (mask above N), verr_index_unbounded (no bound on the index), verr_index_over_min (N above the declared `min`) |
| const_data_in_bounds | `asm { }` | form added: `group[i] @bound(N)`, test data_bound; must-fail twin verr_data_wide |
| slice_bounds, gather_bounds | form existed | must-fail twins verr_slice_range, verr_gather_range (vfy rejects the range) |
| loop_bound | form existed | confirmed (`@bound(N)` on `while` and `loop`, test showcase, must-fail err_loopbound) |
| RegionColumn, RegionColumnStore on mask regions | `asm { }` | form added: `col`, `col4`, `col1` and `store_col` on a `bool` region in a `kernel fn`, tests kernel_mask (maskx4) and kernel_mask8 (maskx8); must-fail twin verr_kernel_mask1 (maskx1) |
| default | verbatim line | row moved to the form that exists: `default @fg(n) @pol(p)` sets the attributes printed on every node (test pipeline_select) |
| ConstI64, LocalGet, LocalSet, CmpEq, MaskNot, Br, BrIf, Block, Loop, MaskAnd, MaskOr, Cast, SysWrite | the idiomatic form existed but the test also used `asm { }` or raw calls | tests replaced by tests that use only the idiomatic form |
| func_proof_base | `asm { }` | no form: see the next table |

## Documented without a Rux form

Rows listed here may name a corpus program as their test; every other row needs a `tests/rux` test written without `asm { }`, `nd_`, `op_`, `st_` or `un_`.

| Row | Reason |
|---|---|
| func_proof_base | The linker writes this proof when it links modules (it moves each function's proof window to the base of the combined proof list); no source program states it, and a program that does is rejected by the verifier outside a link. Rux has no linker step of its own, so there is nothing to write. |
