# Rux coverage: every opcode, directive and proof rule

Checked by `selfhost/check_rux_coverage.sh`: every opcode of `selfhost/asm/opcodes.txt` has exactly one row; the Test column names a program in `selfhost/tests/rux` (`NAME`, whose lowered `NAME.rul` must contain the opcode) or a corpus file (`corpus:PATH`, which must contain it and survive the rul2rux round trip). A row with `unreachable` in the Test column must give the reason in the Rux form column.

## Opcodes

| Opcode | Rux form | Test |
|---|---|---|
| ArenaInput | pipeline fn: `col(arena)` | pipeline_select |
| ConstF64 | f64 literal `2.5` | pipeline_fma_sqrt |
| ArenaSlice | pipeline fn: `slice(arena, lo, hi)` | pipeline_gather |
| ArenaMutate | pipeline fn: `store_col(arena, v)` | pipeline_mutate |
| ConstI64 | integer literal, `const NAME = N` | nd_node |
| LocalGet | read of a `var` or `let` (asm `%x`) | hdr_loop |
| LocalSet | `x = v`, `x += v` (asm `%x = v`) | hdr_loop |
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
| CmpEq | `a == b` | hdr_loop |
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
| MaskAnd | `a && b`; column masks `m1 & m2` | rawops |
| MaskOr | logical or of two bool values (two pipes); column masks with one pipe | rawops |
| Fma | `fma(a, b, c)` | float_builtins |
| MaskNot | `!a` | hdr_loop |
| Cast | `i64(x)`, `u8(x)`, `f64(x)` | asm_stmt |
| BitAnd | `a & b` | brif |
| BitOr | `a` pipe `b` | sys_auto |
| BitXor | `a ^ b` | arith |
| Shl | `a << b` | arith |
| ShrU | `a >> b` | arith |
| Rem | `a % b` | switch_dense |
| RingEnqueue | pipeline fn: `ring_enqueue(x)` | pipeline_slices |
| ShrS | `a >>s b` | arith |
| CmpLtU | `a <u b` | cmp |
| AssertContract | pipeline fn: `assert_finite(x)` | pipeline_mul2 |
| Block | `switch`, loop frames (`while`, `loop`, `for`) | hdr_loop |
| Loop | `while`, `loop { }` | hdr_loop |
| If | `if` / `else` | link_lib |
| Else | `else` | regmove |
| End | closing brace of `fn`, `if`, loop | default_attrs |
| Br | `break`, `continue`, `switch` arms | hdr_loop |
| BrIf | `break if c`, `continue if c`, loop exit tests | hdr_loop |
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
| RegionColumn | kernel fn: `col(region[, len])` | kernel_region |
| RegionColumnStore | kernel fn: `store_col(region[, len], v)` | kernel_region |
| SysArgc | `sys_argc()` | x64_io |
| SysArgv | `sys_argv(i, region, off, max)` | x64_io |
| SysOpenAt | `sys_open_at(dirfd, region, off, len, flags, mode)` | sys_auto |
| SysRead | `sys_read(fd, region, off, len)` | x64_io |
| SysWrite | `sys_write(fd, region, off, len)` | asm_top |
| SysClose | `sys_close(fd)` | chan_eventfd |
| SysStat | `sys_stat`, `sys_fstat` | sys_auto |
| SysClockGettime | `sys_clock(id)` | sys_auto |
| SysExit | `sys_exit(code)` | c_export_exit |
| SysSocket | `sys_socket(d, t, p)` | net_epoll |
| SysSetsockopt | `sys_setsockopt(...)` | net_epoll |
| SysBind | `sys_bind(fd, region, off, len)` | net_epoll |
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
| ChanClose | `close(ch)` | chan_try |
| SysEventfd | `sys_eventfd(init, flags)` | chan_eventfd |
| ChanBindEventfd | `bind_eventfd(ch, fd)` | chan_eventfd |
| TaskSpawn | `spawn(worker, arg)` | chan_basic |
| TaskJoin | `join(h)` | chan_basic |
| TaskSelf | `task_self()` | chan_basic |
| SysCpuCount | `cpu_count()` | chan_basic |
| FfiBuf | `ro(r, off, len)`, `mut(r, off, len)` in an extern call | ffi_sha |
| FfiCall | `extern "lib" fn NAME(...)` call | ffi_worker_safe |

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
| default | `^default ` | verbatim line (`default @fg @pol` only sets the column attributes) | corpus:selfhost/tests/conv/compact_rul_tests/compact_rul_tests_002.rul |
| br_table | `^br_table` | `switch` | switch |
| call_table | `^call_table` | `fntable` | showcase |
| record | `^record ` | `record Name { f: type }` | showcase |

## Proof rules (ProofRuleKind)

| Rule | Needle | Rux form | Test |
|---|---|---|---|
| slice_bounds | `rule=slice_bounds` | pipeline fn: `slice(arena, lo, hi)` | pipeline_gather |
| gather_bounds | `rule=gather_bounds` | pipeline fn: `gather(...)` | pipeline_gather |
| block_sig | `rule=block_sig` | `asm { }` block (value-producing `if`) | corpus:selfhost/tests/x64/ifval.rul |
| loop_bound | `rule=loop_bound` | `while c @bound(N)` | showcase |
| func_sig | `rule=func_sig` | every `fn` | showcase |
| region_decl | `rule=region_decl` | `region` declaration | showcase |
| region_index_in_bounds | `rule=region_index_in_bounds` | `asm { }` block (explicit `proof_N` on a load) | corpus:selfhost/tests/conv/compact_rul_tests/compact_rul_tests_028.rul |
| func_region_effect | `^func_region_effect` | `effects(...)`, footprint | showcase |
| const_data_seg | `^data ` | `data` group | showcase |
| const_data_in_bounds | `rule=const_data_in_bounds` | `asm { }` block (explicit proof for `ConstDataLoad`) | corpus:selfhost/tests/conv/compact_rul_tests/compact_rul_tests_023.rul |
| br_table_spec | `^br_table` | `switch` | switch |
| call_table | `^call_table` | `fntable` | showcase |
| chan_decl | `^chan ` | `chan` | chan_basic |
| func_proof_base | `rule=func_proof_base` | `asm { }` block (v1.1 proof window) | corpus:selfhost/tests/conv/v11_proof_window_record_slab_tests/v11_proof_window_record_slab_tests_001.rul |

## Unreachable opcodes

None: every opcode has a Rux form. Forms marked `asm { }` (explicit proofs, `default`, version-2 headers) stay in the raw escape hatch on purpose: they are verifier input that Rux does not infer.
