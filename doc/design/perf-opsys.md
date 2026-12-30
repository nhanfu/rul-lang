# Opcode hệ điều hành, channel, task, FFI trên x86_64 Linux

Đo ngày 2026-12-29 trên nhánh `claude/perf-op-sys`, tách từ `claude/perf-ftlc` (`2afb65e7`). Mục 5 và 6 của `../rul_isa_card_v1.md`. Máy đo: container Linux x86_64, 4 CPU, gcc 13.3 `-O2 -fno-builtin`; máy ảo dùng chung nên số dao động cỡ 10%.

```sh
sh rux/bootstrap.sh
python3 tools/perf/opsys.py --insns --other=base=DIR_RUX_BUILD_CU
```

Mỗi dòng là một chương trình Rux và một chương trình C gọi cùng số lần và in cùng kết quả. Rux dựng bằng `ruxc --dev` (bỏ bước chứng minh, giữ mọi kiểm tra lúc chạy). `base` là toolchain của `claude/perf-ftlc`. `ns` là thời gian cả chương trình chia số vòng; `insns` là số lệnh user space mỗi vòng (callgrind).

## Bảng

| case | opcodes | C ns | base ns | rux ns | rux - C ns | rux / C | C insns | base insns | rux insns |
|---|---|---|---|---|---|---|---|---|---|
| argc | SysArgc | 0.3 | 0.5 | 0.6 | 0.3 | 2.25 | 2 | 12 | 12 |
| argv | SysArgv | 2.2 | 8.1 | 8.1 | 5.9 | 3.70 | 54 | 122 | 122 |
| clock | SysClockGettime | 22.0 | 107.5 | 23.1 | 1.1 | 1.05 | 23 | 32 | 37 |
| write | SysWrite (file) | 77.3 | 84.6 | 84.8 | 7.5 | 1.10 | 18 | 94 | 94 |
| read | SysRead (file) | 96.5 | 103.4 | 104.3 | 7.8 | 1.08 | 18 | 96 | 96 |
| open_close | SysOpenAt + SysClose | 580.2 | 619.5 | 612.8 | 32.7 | 1.06 | 51 | 383 | 257 |
| stat | SysStat (path) | 246.6 | 263.3 | 265.8 | 19.2 | 1.08 | 25 | 252 | 252 |
| fstat | SysStat (fd) | 110.7 | 118.1 | 118.2 | 7.6 | 1.07 | 21 | 117 | 117 |
| socket_close | SysSocket + SysClose | 1350.2 | 1396.2 | 1364.9 | 14.7 | 1.01 | 30 | 246 | 120 |
| setsockopt | SysSetsockopt | 123.8 | 127.9 | 127.9 | 4.1 | 1.03 | 19 | 65 | 65 |
| bind_listen | SysSocket + SysBind + SysListen + SysClose | 2803.3 | 2875.2 | 2835.6 | 32.4 | 1.01 | 54 | 377 | 251 |
| getsockname | SysGetsockname | 148.1 | 155.1 | 151.6 | 3.5 | 1.02 | 17 | 91 | 91 |
| connect_accept | SysConnect + SysAccept (+ 2 socket/close) | 8548.1 | 8528.5 | 8545.7 | -2.4 | 1.00 | 72 | 678 | 426 |
| udp | SysSendTo + SysRecvFrom | 809.0 | 830.7 | 828.1 | 19.1 | 1.02 | 43 | 329 | 329 |
| tcp | SysWrite + SysRead (socket) | 1330.6 | 1346.8 | 1348.4 | 17.8 | 1.01 | 38 | 191 | 191 |
| epoll_create | SysEpollCreate + SysClose | 590.6 | 621.7 | 612.9 | 22.3 | 1.04 | 26 | 220 | 94 |
| epoll_ctl | SysEpollCtl (ADD + DEL) | 525.0 | 542.0 | 537.3 | 12.3 | 1.02 | 36 | 216 | 216 |
| epoll_wait | SysEpollWait (1 event) | 159.5 | 168.4 | 165.2 | 5.7 | 1.04 | 25 | 168 | 138 |
| eventfd_create | SysEventfd + SysClose | 484.2 | 519.5 | 511.4 | 27.3 | 1.06 | 27 | 252 | 104 |
| eventfd_rw | SysWrite + SysRead (eventfd) | 220.5 | 240.0 | 232.2 | 11.7 | 1.05 | 34 | 214 | 184 |
| chan_try | ChanTrySend + ChanTryRecv + ChanRecvVal | 12.8 | 31.0 | 13.8 | 1.0 | 1.08 | 247 | 406 | 136 |
| chan_block | ChanSend + ChanRecv + ChanRecvVal | 12.7 | 31.9 | 13.7 | 1.0 | 1.08 | 251 | 406 | 136 |
| chan_eagain | ChanTryRecv (empty, EAGAIN) | 4.2 | 7.0 | 5.0 | 0.8 | 1.18 | 89 | 109 | 52 |
| chan_close | ChanClose | 7.7 | 19.8 | 4.5 | -3.2 | 0.58 | 125 | 263 | 49 |
| chan_region | ChanSend + ChanRecv (region, 64 f64) | 32.6 | 53.8 | 41.1 | 8.6 | 1.26 | 294 | 1488 | 1234 |
| chan_res_recv | ChanSend + ChanRecvRes (region, 64 f64) | 32.1 | 55.2 | 41.2 | 9.1 | 1.28 | 294 | 1526 | 1242 |
| chan_res_try_recv | ChanSend + ChanTryRecvRes (region, 64 f64) | 30.3 | 55.1 | 41.3 | 11.0 | 1.36 | 294 | 1526 | 1242 |
| chan_bind | ChanBindEventfd | 3.7 | 3.4 | 4.9 | 1.2 | 1.32 | 70 | 76 | 67 |
| spawn_join | TaskSpawn + TaskJoin | 33497.0 | 55132.4 | 31030.3 | -2466.7 | 0.93 | 2361 | 21889 | 21828 |
| chan_threads | ChanSend + ChanRecv (2 threads, cap 64) | 376.9 | 372.0 | 371.4 | -5.5 | 0.99 | 346 | 428 | 251 |
| task_self | TaskSelf | 0.3 | không dựng được | 0.8 | 0.5 | 2.82 | 2 | - | 16 |
| cpu_count | SysCpuCount | 131.3 | không dựng được | 131.3 | 0.0 | 1.00 | 180 | - | 210 |
| ffi_i64 | FfiCall (2 x i64) | 0.6 | 3.6 | 1.4 | 0.8 | 2.30 | 12 | 60 | 28 |
| ffi_six | FfiCall (6 x i64) | 1.0 | 4.3 | 3.3 | 2.3 | 3.34 | 20 | 76 | 61 |
| ffi_f64 | FfiCall (2 x f64 -> f64) | 0.5 | 2.9 | 1.9 | 1.3 | 3.45 | 9 | 51 | 30 |
| ffi_buf_ro | FfiBuf ro + FfiCall | 0.6 | 4.5 | 3.6 | 2.9 | 5.56 | 14 | 79 | 60 |
| ffi_buf_mut | FfiBuf mut + FfiCall | 0.8 | 5.0 | 3.8 | 3.0 | 4.87 | 14 | 89 | 66 |
| loop_with_chan | vòng tính + 1 ChanTrySend | 1.1 | 3.5 | 1.0 | -0.0 | 0.99 | 9 | 58 | 10 |

`SysExit` và `FailExit` kết thúc tiến trình nên không có số đo; mã máy của chúng là một `syscall` thoát. `RegionColumn`, `RegionColumnStore` thuộc nhóm SIMD dạng cột.

## Theo opcode

Thời gian là của cả dòng đo trong bảng trên (ns mỗi vòng), Rux trước khi sửa, Rux sau khi sửa và C. Opcode đi theo cặp dùng chung một số.

| Opcode | Lệnh | Dòng đo | Trước | Sau | C |
|---|---|---|---:|---:|---:|
| 0x70 | SysArgc | argc | 0.5 | 0.6 | 0.3 |
| 0x71 | SysArgv | argv | 8.1 | 8.1 | 2.2 |
| 0x72 | SysOpenAt | open_close | 620 | 613 | 580 |
| 0x73 | SysRead | read | 103 | 104 | 97 |
| 0x74 | SysWrite | write | 85 | 85 | 77 |
| 0x75 | SysClose | open_close | 620 | 613 | 580 |
| 0x76 | SysStat | stat, fstat | 263, 118 | 266, 118 | 247, 111 |
| 0x77 | SysClockGettime | clock | 108 | 23 | 22 |
| 0x78 | SysExit | không đo (kết thúc tiến trình) | | | |
| 0x79 | SysSocket | socket_close | 1396 | 1365 | 1350 |
| 0x7A | SysSetsockopt | setsockopt | 128 | 128 | 124 |
| 0x7B | SysBind | bind_listen | 2875 | 2836 | 2803 |
| 0x7C | SysListen | bind_listen | 2875 | 2836 | 2803 |
| 0x7D | SysAccept | connect_accept | 8529 | 8546 | 8548 |
| 0x7E | SysConnect | connect_accept | 8529 | 8546 | 8548 |
| 0x7F | SysGetsockname | getsockname | 155 | 152 | 148 |
| 0x80 | SysSendTo | udp | 831 | 828 | 809 |
| 0x81 | SysRecvFrom | udp | 831 | 828 | 809 |
| 0x82 | SysEpollCreate | epoll_create | 622 | 613 | 591 |
| 0x83 | SysEpollCtl | epoll_ctl | 542 | 537 | 525 |
| 0x84 | SysEpollWait | epoll_wait | 168 | 165 | 160 |
| 0x85 | ChanSend | chan_block | 32 | 14 | 13 |
| 0x86 | ChanTrySend | chan_try | 31 | 14 | 13 |
| 0x87 | ChanRecv | chan_block | 32 | 14 | 13 |
| 0x88 | ChanTryRecv | chan_try, chan_eagain | 31, 7.0 | 14, 5.0 | 13, 4.2 |
| 0x89 | ChanRecvVal | chan_block | 32 | 14 | 13 |
| 0x8A | ChanClose | chan_close | 20 | 4.5 | 7.7 |
| 0x8B | SysEventfd | eventfd_create | 520 | 511 | 484 |
| 0x8C | ChanBindEventfd | chan_bind | 3.4 | 4.9 | 3.7 |
| 0x8D | TaskSpawn | spawn_join | 55132 | 31030 | 33497 |
| 0x8E | TaskJoin | spawn_join | 55132 | 31030 | 33497 |
| 0x8F | TaskSelf | task_self | chưa có | 0.8 | 0.3 |
| 0x90 | SysCpuCount | cpu_count | chưa có | 131 | 131 |
| 0x91 | FfiBuf | ffi_buf_ro, ffi_buf_mut | 4.5, 5.0 | 3.6, 3.8 | 0.6, 0.8 |
| 0x92 | FfiCall | ffi_i64, ffi_six, ffi_f64 | 3.6, 4.3, 2.9 | 1.4, 3.3, 1.9 | 0.6, 1.0, 0.5 |
| 0x93 | FailExit | không đo (kết thúc tiến trình) | | | |
| 0x94 | ChanRecvRes | chan_res_recv | 55 | 41 | 32 |
| 0x95 | ChanTryRecvRes | chan_res_try_recv | 55 | 41 | 30 |

## Đã sửa

| Chỗ chậm hoặc thiếu | Nguyên nhân | Sửa |
|---|---|---|
| Mọi chương trình có channel, task hoặc FFI | backend tối ưu bỏ qua cả chương trình | các lệnh này thành lệnh "opaque" do bộ sinh mã cũ viết giữa mã tối ưu (`x6/oanal.rux`); ảnh động (FFI) cũng được tối ưu. Channel chở arena làm mất giả thiết độ dài cố định của arena |
| `SysClockGettime` | gọi syscall thật | gọi `__vdso_clock_gettime` tìm qua auxiliary vector; không có thì dùng syscall |
| `ChanSend`, `ChanRecv`, `ChanClose` khi không có task | khóa, đánh thức và quét 16 ô bind vẫn lưu thanh ghi và chạy | thoát sớm khi chưa có task và chưa bind |
| `TaskSpawn` + `TaskJoin` | mỗi lần map lại stack 8 MiB và block, chạm trang mới | giữ lại trong ô task sau join; stack trả trang cho kernel, chừa 64 KiB trên cùng |
| `SysClose` | quét 16 ô bind mỗi lần | bỏ qua khi chưa bind |
| `TaskSelf`, `SysCpuCount` | backend x86_64 từ chối | đã viết: `(gen << 16) \| slot` theo `rul_spec_v1.md`; số CPU trong affinity mask |
| Lỗi: `ChanBindEventfd` sau `TaskSpawn` | bảng bind nằm trong block của từng thread, worker không thấy bind mới: `epoll_wait` không được đánh thức | một bảng cho cả chương trình, sửa dưới khóa (test `chan_bind_late`) |

## Còn chậm hơn C

- FFI: còn 1 đến 3 ns mỗi lời gọi. Quanh `FfiBuf` và `FfiCall` mọi thanh ghi đang sống được cất và nạp lại, và đối số đi qua stack. Muốn bằng C cần lệnh FFI riêng trong backend tối ưu.
- Syscall file và socket: thêm 4 đến 33 ns, từ 1% đến 10% của chính syscall. Là kiểm tra quyền, bảng fd ảo, kiểm tra biên và cất thanh ghi. Giữ nguyên.
- `SysArgv`: 8 ns so với 2 ns (vòng tìm NUL từng byte). Chưa sửa.
- `ChanSend`/`ChanRecv` chở arena: chậm 1,3 lần (`rep movsb` cho khối nhỏ).

## Thấy nhưng chưa sửa

`cap auto` của `sys_open_at` với cờ ghi (ví dụ 577) chỉ suy ra `FS_READ`, nên lúc chạy lời gọi trả -1. Phải khai `FS_WRITE` bằng tay.
