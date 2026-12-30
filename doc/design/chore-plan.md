# Chore plan: lỗi còn mở và việc dở dang

Trạng thái: đã chạy hàng đợi ngày 2026-12-28 trên nhánh `claude/chore` (mục đã làm ghi DONE ở dòng của nó). Viết và đo trên `develop` tại `1397150a` (Linux x86_64, `rux/bootstrap.sh`: stage 2 bằng stage 3, asm 405004, vfy 557034, x64 364714 byte). Chỉ mục: `doc/design/master-plan.md`.

Chủ dự án yêu cầu ngày 2026-12-28: gom các lỗi đang ghi nhận, phần huỷ coroutine của Rux I/O v2, `ArrowIPC` thay cho allocator, phần module còn thiếu, các mục còn mở của crash-proof plan và các plan dang dở khác vào một kế hoạch, kèm cách chia việc cho agent.

Quyết định của chủ dự án ngày 2026-12-28, sau khi đọc bản kế hoạch: bắt đầu làm ngay; bỏ phần CI vì chưa cần; `ArrowIPC` (mục 5) làm sau. Vì vậy D-CH1, D-CH2, D-CH3, D-CH6 và D-CH7 làm theo cột "Đề xuất" của mục 8.1; chủ dự án chưa trả lời riêng từng câu và vẫn đổi được.

"Tái hiện" nghĩa là đã chạy trên `1397150a` và thấy đúng như mô tả (chương trình ở mục 9). "Theo tài liệu" nghĩa là chưa chạy lại.

## 1. Lỗi đã tái hiện

| Mã | Lỗi | Thấy gì | Hướng sửa (test đỏ viết trước) | Hàng đợi |
|---|---|---|---|---|
| B1 | **`!=` trong `ensures` / `invariant` không sinh nghĩa vụ.** `ensures result == 0 && x != 5` và `invariant 0 <= i && x != 5` vẫn build như đã chứng minh (ghi ở `rux-proof.md`, "Open, found with it" cạnh D-P99). Ngược lại `invariant k != 0` không cho sự kiện nào cho phép chia | build được, chạy với `x = 5` thoát 63; `invariant k != 0` rồi `100 / k` bị từ chối | sinh nghĩa vụ cho phần `!=` theo cách tách hai phía của D-P104, hoặc từ chối nó như `f64` (D-P99). **DONE** (b7ce4165): phần `!=`, `\|\|` của `ensures`/`invariant` nay có nghĩa vụ riêng (D-P107) | front end |
| B2 | **`requires` của `worker fn` không được chứng minh lúc compile** (`learn-from-blood.md`, dòng "Lỗ có sẵn") | `io_async(io_threaded(), pos, 0 - 5)` với `requires x > 0` build được, chạy thoát 63 | chứng minh `requires` tại mọi nơi sinh worker (`spawn`, `io_async`, `io_concurrent`, group) như lời gọi thường. **DONE** (D-P112, làm cùng C7): nặng hơn mô tả, bản build mặc định không kiểm cả lúc chạy (`pos` chạy với -5), nên có thể tới 71 hoặc 72 | front end |
| B3 | **`@bound`, `@depth` sai vẫn build được; đệ quy không có `@depth` chỉ kiểm lúc chạy (78)** (`crash-proof-plan.md` mục 6) | `@bound(3)` cho 10 vòng: trap 70; `@depth(5)` cho 50 tầng: trap 70; đệ quy 100 triệu tầng với `cap auto`: thoát 78 (với `cap STDIO` thì bị từ chối) | chứng minh số vòng và độ sâu, không chứng minh được thì là lỗi compile. Cần D-CH1. **DONE** (7272b05c, 5cabd8a0): `@bound` và `@depth` được chứng minh, không chứng minh được là lỗi compile; muốn bỏ thì khai `DIVERGE` (D-P109, D-P110) | front end, rồi nhân |
| B4 | **`store::give` làm hai danh sách dùng chung một khối** (`rux-allocator.md` mục 2) | cấp `xs`, `store::give(xs.off, xs.size)`, cấp `ys`: đọc `xs[0]` ra giá trị của `ys` (thoát 22 thay vì 11) | `store.rux` thành struct kín, `give` chỉ nhận chủ sở hữu (mục 3 của giai đoạn 3 allocator, test `err_store_give`). 13 module trong `stdlib/zig` dùng nó. **DONE** (`8fd517ed`): `opaque struct Block` và `Rows` giữ vị trí, `give` chỉ nhận `Block` và làm rỗng nó, đọc ghi được so với khối của chủ, `store::deinit` dừng khi còn khối đang dùng | thư viện |
| B5 | **`rux --no-check` in giá trị đã bị từ chối thành chữ đầu của chương trình** | `let x = y[0]` với `y` là số: Rul ra `_ = SysExit cap` | in giá trị 0. Zig oracle đang chép đúng lỗi này (`rux/oracle/PORT.md`), sửa cả hai trong một bước. **DONE** (66956ee9): in số 0, sửa cả Zig oracle | front end + oracle |
| B6 | **`std::panic()` của `stdlib/zig` bị coi là có trở về** (`crash-proof-plan.md` mục 6) | `if x == 0 { std::panic() }` rồi `100 / x` bị từ chối | đánh dấu `noreturn` (từ khoá đã có) và để bộ sinh nghĩa vụ dùng nó. Đây là thiếu sót của chứng minh, không gây crash. **DONE** (526d0962): `std::panic()` là `noreturn` (D-P108) | front end |
| B7 | **Runtime Windows: ô biến toàn cục khai trùng chỗ.** `G_PRT_PATH..G_PRT_STAT` (40 đến 44, `rux/x6/defs.rux`) trùng `G_DYNOFF..G_INTERPOFF` (40 đến 44, `rux/x6/rt.rux`) | đọc code; **chưa** có chương trình nào sai vì nó, và chưa biết hai nhóm có bao giờ cùng dùng trong một lần build | dời `G_PRT_*` sang ô trống, thêm một kiểm tra trùng ô trong gate. **DONE** (`6d8cc342`): ô 73 đến 77, gate `check_slots.sh` cho 11 chương trình, `check_x64.sh` cũng chạy nó. Trong một lần build hai nhóm không gây sai: `ffi_emit` ghi `G_DYN*` sau khi mọi chỗ đọc `G_PRT_*` đã xong. Chưa chạy trên Windows | backend |

## 2. Nghi ngờ, chưa xác nhận

| Mã | Nội dung | Việc cần làm |
|---|---|---|
| U1 | `vfy` nhận 3788 trong 18443 dòng proof bị sửa sai (`rux/oracle/PORT.md`, Z5b; danh sách ở `rux/build/rux_zig_gaps.txt` sau khi chạy `check_rux_zig.sh`). Phần lớn là `loop_bound` (1365 tăng, 1469 giảm) và `region_decl` (938) | với mỗi nhóm ứng viên, viết một chương trình đi qua `vfy` nhờ proof sai rồi đọc hoặc ghi ngoài vùng. Có thì là lỗi, không thì ghi lý do. Chia theo luật, mỗi agent một nhóm. **DONE**: `vfy` không có lỗ hổng, vì các trường bị sửa đều được code sinh ra kiểm lúc chạy (bảng trong `PORT.md`); 10634 dòng sửa sai mà `vfy` nhận, chạy thật trên x64: không lần nào truy cập ngoài vùng, chỉ có kết quả đúng nghĩa hoặc trap 70, 71, 74. Lỗi nằm ở backend `wasm`, đã sửa: `ConstDataLoad` không kiểm chỉ số (đọc sang segment bên cạnh), đọc sai cửa sổ `func_proof_base` (vòng lặp vượt bound), region `input` thiếu chỗ cho byte thứ `max + 1` |
| U2 | `rt_wait` có thể thoát mã 75 nhầm khi futex tỉnh giả (`packages/verify/README.md`, mô hình `chan_futex`, đột biến 9) | đưa thread ra khỏi `nwait` khi tỉnh mà từ tiến độ chưa đổi; chạy `rux/check_verify.sh`. **DONE** (`6568d9a8`): tái hiện được trên runtime thật bằng gdb (thoát 75 thay vì 42). `rt_wait` nay ngủ lại khi từ tiến độ chưa đổi; mô hình có futex tỉnh giả, đột biến 9 là code cũ; `rux/tests/spurious` chạy trong `check_verify.sh` khi máy có gdb |

## 3. Crash-proof plan: những mục còn mở

Đối chiếu `crash-proof-plan.md` với code ngày 2026-12-28.

| Mã | Mục | Tình trạng | Hàng đợi |
|---|---|---|---|
| (B3) | 78 và `@bound` | **DONE**, xem B3 | front end, nhân |
| (B1, B2, B6) | guard `!=` ngoài `requires`; worker; `panic()` | **DONE**, xem mục 1 | front end |
| C1 | P2: ngân sách bộ nhớ `mem <N>` | chưa có: `mem 1024` báo "expected a declaration". Cần D-CH2. **DONE** (e24fc577, 5e6ad2dc): `mem N` (byte), tổng `max` mọi region vượt `N` là lỗi compile; phần không tính ghi ở `crash-proof-plan.md` P2 | front end |
| C2 | P3: dòng `trap NN:` trên backend khác | `a64`, `wasm`, `tier0` không có chuỗi thông báo trap. `--shared` và Windows: theo tài liệu là chưa đổi, chưa kiểm. **DONE** (`524ff683`): xem `crash-proof-plan.md` P3, gate `check_traps.sh`. Tìm thêm và sửa: khoảng sai của lời gọi hệ thống trong một worker chỉ dừng thread đó và chương trình treo; chương trình Windows không có region dùng ô đếm độ sâu chưa về 0 trên stack. Chưa chạy trên Windows, macOS, AArch64 thật | backend |
| C3 | P3: trap 74 do OS từ chối bộ nhớ | **DONE** (`a2d200c7`): `ulimit -v` làm OS từ chối `mmap`, chương trình thoát 74 và in dòng của nó; ca nằm trong `check_traps.sh`. Kernel giết process khi hết RAM thật: chưa kiểm chứng | độc lập |
| C4 | P3b Q3, Q4: `res_socket`, `res_bind`, `res_connect`, ..., `res_sendto`, `res_epoll_*` | chưa có trong compiler. **DONE** (3b1aedb5, 86948377): 13 lệnh mạng `res_socket` .. `res_eventfd`. Tìm ra và sửa một lỗi của `vfy` (`G_PADDR` trùng ô kiểu của biến cục bộ 1) | front end |
| C5 | P3b Q5: mã lỗi channel thành `Err`; nhận region qua channel còn trap 74 | **DONE** (2026-12-28), theo cả ba đề xuất dưới bảng: `res_send`, `res_try_send`, `res_recv`, `res_try_recv`, `res_spawn`; nhận region khi hệ thống từ chối bộ nhớ là `Err(ENOMEM)`, phần tử còn trong channel, region của bên nhận vẫn đã drop. Thiết kế và luật ở `error-handling.md` mục 3.3 | front end, backend |
| C6 | P3b Q6: `sys_argv` | **DONE** (2026-12-28): thêm `res_argv` cạnh `sys_argv` (giữ nguyên): `Ok(độ dài)`, `Err(EINVAL)` khi không có tham số đó, `Err(ERANGE)` khi không đủ chỗ. Tài liệu chỉ ghi "có thể giữ `-errno`", nên làm dạng thêm vào, không đổi dạng cũ | front end |
| C7 | P4: bảng mã trap nào có nghĩa vụ lúc compile, mã nào chỉ kiểm lúc chạy; 75, 76, 77 ghi "chưa kiểm chứng" | **DONE** (2026-12-28): bảng ở `crash-proof-plan.md` mục 5, P4; 14 ca mới và một phép kiểm bảng trong `rux/tests/crash/run.sh`. Đúng là 75, 77 không có nghĩa vụ; 76 cũng không, nhưng `rulc` mặc định từ chối mọi `call bảng[i]` (nay đã chứng minh được, D-P114). Tìm thêm: B2 còn mở (đã vá, D-P112); 78 vẫn tới được mà không có `DIVERGE` (đã vá, D-P113); 71 qua `data`, `nul`, `gather` | độc lập (tài liệu và test) |
| C8 | Một worker cũng gọi được như hàm thường nên chưa có sự kiện độ dài region lúc bắt đầu | giới hạn của chứng minh, ghi ở mục 6. **DONE** (75c1fd1d, D-P111): worker chỉ được `spawn` có độ dài region bằng 0 lúc bắt đầu; worker còn được gọi cách khác thì không, dùng `new` | front end |
| C9 | Theo đề xuất của D-CH3: `--dev` có từ chối `requires` không chứng minh được không; bắt `SIGTERM`; ghi bền bằng `fsync` | giữ `--dev` như nay; hai việc kia chờ khi có chương trình cần | |

**C5: câu hỏi thiết kế** (đã làm theo đề xuất ngày 2026-12-28; `res_spawn` có, vì nhỏ. Runtime `sys.S` không phải sửa: bộ nhớ vốn được xin trước khi lấy phần tử, chỉ thiếu đường trả lỗi). Trước đó: `send` trả 0 hoặc -32 (channel đã đóng); `try_send` thêm -11 (đầy); `recv` trả 1 (có), 0 (đã đóng và hết); `try_recv` thêm -11 (rỗng); nhận region khi hệ thống từ chối bộ nhớ là trap 74 trong runtime.
1. Tên và nghĩa của `Ok`: đề xuất thêm `res_send`, `res_try_send` (`Ok(0)`, `Err(EPIPE)`, `Err(EAGAIN)`) và `res_recv`, `res_try_recv` với `Ok(1)` là có giá trị, `Ok(0)` là đã đóng, giống `Ok(0)` của `res_read` ở cuối file. Cách khác: "đã đóng" là `Err(EPIPE)`; khi đó mọi vòng lặp nhận kết thúc ở nhánh `Err`.
2. Nhận region khi thiếu bộ nhớ: đề xuất xin bộ nhớ **trước** khi lấy phần tử khỏi vòng đệm. Thất bại thì trả `Err(ENOMEM)`, phần tử còn nguyên trong channel và bên gửi không cần biết. Việc này sửa runtime (`rux/rt/sys.S`, hàng đợi backend), và `vfy` phải biết region của bên nhận vẫn ở trạng thái đã drop trên nhánh lỗi: hôm nay `recv` luôn đưa region về `owned`.
3. `spawn` quá 64 task trả handle -11: có cần `res_spawn` không.

Ba chỗ trong `crash-proof-plan.md` đã cũ, đã sửa ngày 2026-12-28 (mục 7.3): trap 72 nay có in dòng stderr (`K_TRAP72`, `rux/x6/base.rux`); dạng thô `op_Cast` nay bị từ chối ("raw node forms ... are not Rux"), nên khoảng trống của P1-73 đã đóng với mã Rux; dòng của trap 74 đã nói cả trường hợp hệ thống từ chối bộ nhớ.

`Q7` (kết quả mang payload khác `i64`) và `Q8` (dạng ngắn chuyển lỗi lên) chủ dự án đã quyết chưa làm; `Q9` là N5.

## 4. Rux I/O v2: huỷ coroutine

| Mã | Việc | Chi tiết |
|---|---|---|
| I1 | Huỷ coroutine đang treo (V2-7; `rux-io-v2.md` D12-29) | mỗi lần kiểm tra lại, coroutine gọi `io_cancelled` trước; cần giá trị `Io` trong bản ghi của coroutine và lowering cho `io_cancelled`. Hiện coroutine bị huỷ vẫn chờ như thao tác chặn. Mục 6 của plan không có test cho việc này, phải viết test đỏ trước. **DONE** (commit `I1, I2`, D12-38): `io_cancel` trên coroutine đặt một ô trong bản ghi, `io_await_fd` xem ô đó trước và trả -125 một lần |
| I2 | (tìm thêm) Ô nháp dùng chung giữa các coroutine (D12-17, D12-28, D12-31; `rux-io-v2.md` mục 8) | eventfd, đầu ra epoll, ô `sys_close`, ô `coro_resume` là một region chung; hai thread resume hai handle cùng lúc sẽ dùng chung. Chưa thử. Sửa: ô riêng cho mỗi coroutine. **DONE** (cùng commit): thử rồi, hai thread không dùng chung được vì `vfy` từ chối thread poll coroutine (D12-40), nên giữ ô chung. Tìm ra và sửa lỗi thật của ô chung: đọc hỏng thì trả số đếm cũ của coroutine khác (D12-39) |

Làm I2 cùng đợt với I1, một agent, vì cùng sửa bản ghi coroutine (`rux/rx/cs.rux`).

## 5. `ArrowIPC` thay cho allocator (HOÃN)

**HOÃN** (chủ dự án, 2026-12-28): A0 đến A5 chưa làm, giữ nguyên nội dung để làm sau. Trong lúc đó `Arena<T>` của thư viện, nay tên `StrPool<T>`, vẫn được giữ và dùng.

Thiết kế ở `arena-arrow-lanes.md` mục 4. Chủ dự án quyết ngày 2026-12-28: `ArrowIPC` là kiểu generic (`Arrow<u8>`, `Arrow<Employee>`), thay `Arena<T>` để chứa nhiều chuỗi độ dài khác nhau, có thêm, xoá, sửa kiểu DuckDB nhưng đơn giản, chỉ trên bộ nhớ.

| Mã | Việc | Agent | Phụ thuộc |
|---|---|---|---|
| A0 | Thiết kế phần ngôn ngữ cho `Arrow<T>`: cột theo trường của struct (hôm nay generic không làm được), cột chuỗi. Cần D-CH4 | 1 | |
| A1 | Bố cục Arrow trên bộ nhớ, `Arrow<u8>` và `Arrow<i64>`, chuỗi, `append`, `get`, bitmap | 1 | đổi tên `arena` đã merge; A0 |
| A2 | Lớp phủ cho sửa, bitmap xoá, `compact`, luật từ chối tham chiếu cũ | 1 | A1 |
| A3 | Flatbuffers tối thiểu, đọc ghi IPC (ghi thì trộn lớp phủ trước) | 1, song song với A2 | A1 |
| A4 | Gate: khứ hồi pyarrow, file mẫu, fuzz; test tương đương với `Arena<T>` | 1 | A2, A3 |
| A5 | Chuyển ví dụ nhân viên sang `Arrow<T>`, rồi bỏ `Arena<T>` | 1 | A4 đạt; D-CH5 |

Ảnh hưởng tới allocator:

- Giai đoạn 3 của `rux-allocator.md`: ba mục (khoảng giá trị cho trường, chứng minh thư viện khớp Lean, đưa thẻ cho code C) hoãn và xem lại khi `ArrowIPC` xong bản 1. Mục thứ tư, sửa `store.rux`, vẫn làm vì là lỗi riêng (B4): `ArrowIPC` không sửa nó.
- Đổi tên `Arena<T>` đang được làm trên nhánh `claude/rename-arena` (phiên khác; **không đụng nhánh đó**). Nhánh đó đặt tên `StrPool<T>`, khác `TextPool<T>` mà `arena-arrow-lanes.md` đề xuất. Thư viện đổi tên vẫn cần cho tới khi A5 xong, vì `arena` thành từ khoá.

## 6. Module: phần còn thiếu

Thử ngày 2026-12-28 với module `use m.x` (`rux-modules.md` mục 5):

| Mã | Trong module | Tình trạng |
|---|---|---|
| M1 | `worker fn` | bị từ chối: "a module holds only ..., not: `worker`". **DONE** (75c6ecb8, df4a9f40, D-N47) |
| M2 | `coro fn` | bị từ chối, như trên. **DONE** (cùng commit, D-N47) |
| M3 | `chan` | bị từ chối, như trên. **DONE** (cùng commit): `chan` là riêng của module (D-N48) |
| M4 | hàm private | chưa có cú pháp (`private fn` báo "expected a declaration"); mọi `fn` của module đều gọi được từ ngoài. Cần D-CH6. **DONE** (cùng commit): `private fn`, mặc định public (D-N49) |

`data` (D-N34) và `extern` (D-N38) **đã dùng được** trong module. Một agent làm cả M1 đến M4 (`rux/rx/mods.rux` và Zig oracle).

## 7. Việc dở dang khác tìm thấy khi rà

### 7.1 Gate

| Mã | Việc | Bằng chứng |
|---|---|---|
| G1 | `rux/tools/check_tools.sh` không tham số thì dừng "unknown tool inspect": danh sách mặc định còn các công cụ đã xoá. `check_tools.sh decompile` đạt 220/220. **XONG** (2026-12-28): mặc định nay là `decompile`, đạt 220/220 plain và compact | chạy ngày 2026-12-28 |
| G2 | `check_opt`: 225 cùng byte, `vfy` từ chối 2 kết quả tối ưu (`rux/tests/wp-tier0/r05_bounds.rl`, `rux/wasm/tests/w2_oob.rl`). Cần xác định là lỗi của `opt` hay 2 ca này nên được tính là "từ chối đúng". **XONG** (2026-12-28): `opt` không sai. Hai ca này cố ý truy cập ngoài region; `vfy` từ chối cả ảnh đầu vào với cùng lỗi `RegionIndexOutOfBounds`. Gate đếm riêng 2 ca "refused-as-expected", chỉ khi đầu vào và đầu ra bị từ chối vì cùng một lỗi | chạy ngày 2026-12-28; có từ `db7227f5` |
| G3 | `check_rul50`: 492 cùng, 14 lệch vì 14 chương trình nay không build được (chỉ số hoặc khoảng chưa chứng minh): RUL50-16, 17, 19, 25, 26, 30, 32, 38, 39, 40, 43, 44, 45, 47. Sửa: thêm guard vào chương trình. **XONG** (2026-12-28): cả 14 build được có chứng minh; 647 cùng, 83 guarded, 0 lệch. 83 ca đó bản gốc trap 71/74 (thiếu đầu vào hoặc tham số), nay chương trình thoát 2 vì `sys_exit` không trả được 71; danh sách ở `tools/bench/rul50/guarded.txt`, dùng chung với `check_x64` (3 ca) và `check_m8` (3 ca). Còn nhớ: RUL50-16 có `@bound(64)` nhưng nhận `n` tới 255 (trap 70), sẽ bị từ chối khi B3 xong | chạy ngày 2026-12-28 |
| G4 | `rux/tools/decompile/decompile.rux` build ra `NOT VERIFIED` (nhân từ chối một chỉ số). **XONG** (2026-12-28): 41 chỗ chưa chứng minh nay đi qua hàm truy cập có kiểm tra (`at`, `put`, `putb`, `b8` trong `dc/base.rux`; ngoài khoảng thì thoát 4 thay vì trap 71), `rulc` nhận không cần `--allow-unverified`, 220/220 như cũ. Giới hạn mới: `--compact` nhận tối đa 800000 node (trước 1677721), vì guard với hằng số trên 2^24 không cho sự kiện | chạy ngày 2026-12-28 |

### 7.2 Chứng minh

| Mã | Việc | Nguồn |
|---|---|---|
| O1 | Bốn nhu cầu của bộ chứng minh do thư viện toán nêu (luật R9 nhiều sự kiện, `power(k)` trong `ensures`, tuyển không cho sự kiện, luật không dùng được qua contract). **XONG 3/4** (2026-12-28), kernel không đổi: R9 nhận hệ số trên 1 với tới 13 sự kiện (thư viện bỏ bản sao `q` và vòng lặp thừa); `power(k)` trong contract của hàm được gọi giữ giá trị tại đối số; tuyển trong `ensures` của hàm được gọi được chứng minh theo từng nhánh. Nhu cầu 4 xong một phần (`rux/math/tests/laws.rux`). Trùng tên với thư viện: **XONG** (2026-12-28), hàm ẩn trong contract nay viết `imath::min`, `imath::max`, `imath::ilog2`, `imath::pow2`, thư viện giữ `math::` (`rux/math/tests/contract.rux`). Các luật tăng của `pow2`, `ilog2` còn mở | `math-library.md`, "Needs of the proof tools" |
| O2 | Gate `ok_ledger_n` (spec tính tổng trên region với chỉ số symbolic) vẫn OPEN; `rux/tests/proof` không có chương trình ledger. Cần biết còn muốn làm không (D-CH7) | `rux-proof.md` mục 26 đến 35 |

### 7.3 Tài liệu ghi trạng thái cũ (một agent, chỉ tài liệu)

**XONG** (2026-12-28): mọi dòng dưới đây đã đối chiếu với code rồi sửa. Phần "Thực tế" của `rux-semantics-l0.md` đúng một phần: `RulSem.lean` là L0 cho một tập con của Rux; ngữ nghĩa của Rul chưa có.

| Tài liệu | Đang ghi | Thực tế |
|---|---|---|
| `doc/PLAN.md` | tự dựng mới xong Phase 1 đến 3 | Rust đã xoá, các backend đã có trong `rux/` |
| `aarch64-linux.md`, `macos-aarch64.md`, `windows-x64.md` | "design only" | đã có backend và `check_aarch64.sh`, `check_macos.sh`, `check_windows.sh` (trên Linux x86_64 chỉ kiểm cấu trúc file, chưa chạy trên máy đích) |
| `zig-oracle-plan.md` | "not started" | đã xong và merge (753/753) |
| `learn-from-blood.md` | `learn-from-blood-impl` chưa merge | đã merge vào `develop` |
| `highlevel.md`, `rux-types.md` | chưa làm, đề xuất | đã làm |
| `rux-semantics-l0.md`, `memsafe-complete.md` mục 6 | L0 chưa có code Lean | `tools/lean/RulSem.lean` là L0 |
| `rux-modules.md` mục 5 | `data`, `extern` chưa được; compiler là một file | đã được; compiler đã tách module |
| `crash-proof-plan.md` | ba chỗ ở mục 3 của tài liệu này | |

### 7.4 Đã xem và không đưa vào

- Đã có dòng riêng trong `master-plan.md`, không chép lại: N1 đến N8, `try` và lỗi cấp phát (N5, gồm cả `bytes::push` bỏ mất byte), chi phí T6 và các cận dưới còn lại, editor E3 đến E7, package giai đoạn 2 và 3, test X1 đến X4, phần còn lại của `learn-from-blood.md`.
- Đã quyết là không làm hoặc hoãn: ngoại lệ E1 đến E5 của `memsafe-complete.md` (định lý mức compiler L1, L3 không được tuyên bố); Rux I/O v1 P5 (D-P5), vòng lặp sự kiện trong thao tác io (D-P4), chỉ `io_cancelled` là điểm huỷ, `Select` chỉ có nguồn channel; điểm treo coroutine chỉ ở mức ngoài cùng (V2-8); các giới hạn đã ghi của kiểu dữ liệu.
- Không rà từng mục: nhật ký `rux-proof.md`, `rux-progress.md`, `rux-open-questions.md`, `rux-kernel-general.md` ngoài các dòng ghi OPEN hoặc NOT MET.

## 8. Phân phối công việc cho agent

Luật chung theo `roadmap.md` mục 9.1 và 9.4: mỗi agent một worktree, một nhánh mỗi bước (`claude/chore-<mã>`), chủ dự án merge; file dùng chung đi theo hàng đợi, mỗi lúc một agent; mỗi thay đổi front end cập nhật `rux/oracle/zig` trong cùng bước; nhiều nhất khoảng một nửa số nhân CPU chạy cùng lúc.

**Điều kiện đầu:** việc đổi tên `arena` (N7 R, "mọi việc khác dừng") đã merge. Trước đó chỉ làm việc đọc: phân loại U1.

| Làn | Thứ tự việc | Agent | Màu |
|---|---|---|---|
| Hàng đợi front end | B1 → B2 → B5 → B6 → B3 (phần front end) → M1..M4 → I1, I2 → C4 → C1, C5, C6, C8 | 1, tuần tự | vàng |
| Hàng đợi nhân chứng minh | B3 (phần nhân, sau D-CH1) → O1 → O2 nếu còn muốn | 1, tuần tự | vàng |
| Hàng đợi backend | B7 → U2 → C2 | 1, tuần tự | vàng |
| Thư viện | B4 | 1 | xanh |
| `ArrowIPC`: phần đầu (HOÃN) | A1 → A2 | 1 | xanh |
| `ArrowIPC` còn lại (HOÃN) | A3 (song song A2) → A4 → A5 | 1 đến 2 | xanh |
| Gate, tài liệu | G1, G3, G2, G4 và mục 7.3 (xong); C3; C7 (sau B1..B3) | 1 | xanh |
| Phân loại U1 | mỗi nhóm luật một agent | 2 đến 3 song song | xanh |
| Chủ dự án | D-CH4 và D-CH5 (khi làm lại mục 5), merge | | xám |

**So với các mục mới của master plan (đề xuất):** B1, B2, B3 làm chương trình "đã chứng minh" vẫn dừng, nên đứng trước `try` (N5 Q9a) trong hàng đợi front end. Các việc còn lại của hàng đợi này xen giữa các mục N theo thứ tự ở trên. Các làn thư viện, gate, tài liệu chạy song song với đợt 1.

### 8.1 Quyết định cần chủ dự án

| Nr | Câu hỏi | Đề xuất |
|---|---|---|
| D-CH1 | 78 và `@bound`: bắt buộc chứng minh, hay giữ kiểm lúc chạy | bắt buộc chứng minh `@bound` trước (cùng cơ chế `iterations`), rồi mới tới độ sâu đệ quy. **Theo đề xuất** (2026-12-28) |
| D-CH2 | Cú pháp ngân sách bộ nhớ | `mem <N>` như crash-proof plan. **Theo đề xuất** (2026-12-28) |
| D-CH3 | `--dev`, `SIGTERM`, `fsync` | giữ `--dev` như nay; `SIGTERM` và `fsync` để thành mục riêng khi có chương trình cần. **Theo đề xuất** (2026-12-28) |
| D-CH4 | `Arrow<Employee>` lấy cột theo trường bằng cách nào | compiler sinh một cột cho mỗi trường lúc biên dịch (không đọc bảng mô tả lúc chạy), để chỉ số vẫn chứng minh được. (Hoãn cùng mục 5) |
| D-CH5 | Khi nào xoá `Arena<T>`, và giữ luật cấm tham chiếu cũ sau `compact` không | xoá khi A4 đạt test tương đương; giữ luật. (Hoãn cùng mục 5) |
| D-CH6 | Cú pháp hàm private trong module | `private fn`, mặc định vẫn public để code cũ không đổi. **Theo đề xuất** (2026-12-28) |
| D-CH7 | Còn muốn gate ledger (O2) không | hoãn tới khi có chương trình thật cần. **Theo đề xuất** (2026-12-28) |

## 9. Chương trình tái hiện

Build bằng `rux/build/ruxc --lib=stdlib X.rux X`.

```rux
# B1: build được, chạy thoát 63
cap STDIO
fn f(x: i64) -> i64 requires 0 <= x && x <= 10 ensures result == 0 && x != 5 {
  return 0
}
entry fn main() -> i64 { sys_exit(f(5)) return 0 }
```

```rux
# B2: build được, chạy thoát 63
cap auto
worker fn pos(x: i64) -> i64 requires x > 0 { return x }
entry fn main() -> i64 {
  let io = io_threaded()
  let f = io_async(io, pos, 0 - 5)
  let r = io_await(io, f)
  sys_exit(100 + r)
  return 0
}
```

```rux
# B3: build được, chạy trap 70
cap STDIO
fn count(n: i64) -> i64 requires 0 <= n && n <= 100 {
  var i = 0
  while i < n @bound(3) { i += 1 }
  return i
}
entry fn main() -> i64 { sys_exit(count(10)) return 0 }
```

```rux
# B4: thoát 22, mong đợi 11
cap STDIO
use zig.array_list { ArrayList }
use zig.store
region xs: ArrayList<i64>
region ys: ArrayList<i64>
entry fn main() -> i64 {
  let a = array_list::append(xs, 11)
  let g = store::give(xs.off, xs.size)
  let b = array_list::append(ys, 22)
  if 0 < xs.len {
    sys_exit(array_list::get(xs, 0))
  }
  sys_exit(99)
  return 0
}
```

```rux
# B5: rux x.rux --no-check < x.rux in ra "_ = SysExit cap"
cap auto
entry fn main() -> i64 {
  let y = 5
  let x = y[0]
  sys_exit(x)
  return 0
}
```
