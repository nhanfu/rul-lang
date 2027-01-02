# Kế hoạch: chứng minh không crash với các lỗi kiểm soát được

Trạng thái: đang làm. Đã xong P0 (bộ thử `rux/tests/crash`), phần P1 cho mã 72, guard `!=` và mã 74 (mục 5; chi tiết D-P103 đến D-P105 trong `rux-proof.md`), P3 cho file chạy Linux x86_64, và P3b giai đoạn Q1 đến Q6 (`error-handling.md` mục 11). Ngày 2026-12-28 xong P1 cho 73 (`i64_sat`, D-P106). Cùng ngày xong 70 và 78 (D-P109, D-P110) và P2 (`mem N`), P3 cho các backend khác, và bảng mã của P4 (mục 5). Còn lại: `try` cho lỗi cấp phát (P3b Q9), và các mã mà bảng P4 ghi là chưa chặn (70, 71, 75, 77, 78). Sửa ngày 2026-12-27 tại `db7227f5`: ghi quyết định về `requires` (mục 4.1), chia lỗi thành ba lớp (mục 1.1), đóng nghi vấn `mmap` lúc khởi động (mục 3), lỗi I/O chuyển sang `doc/design/error-handling.md`. Chỉ mục các việc đang mở: `doc/design/master-plan.md`. Rà lại ngày 2026-12-28 tại `1397150a`: các mục còn mở, chỗ đã cũ và cách chia việc ở `doc/design/chore-plan.md` mục 3. Đường dẫn theo bố cục hiện tại của `develop` (`rux/`, `doc/`). Tài liệu này tổng hợp các loại crash, cái Rux đã chặn lúc biên dịch, khoảng trống đã kiểm chứng, và các bước để thu hẹp khoảng trống đó.

## 1. Các loại crash

Trap do runtime (mã đóng băng trong `doc/rul_spec_v1.md`, mục "ISA trap exit codes"):

| Mã | Nguyên nhân | Chặn lúc biên dịch hiện nay? |
|---|---|---|
| 70 | Vòng lặp vượt `@bound`; `AssertContract` (`requires`/assert) sai lúc chạy; vượt `DepthBound` | Có: vòng lặp không có `@bound` bị từ chối. `requires` không chứng minh được lúc gọi bị từ chối (mục 4.1); chỉ `--dev` mới để nó thành kiểm tra lúc chạy |
| 71 | Chỉ số ngoài `arena`, `ConstData`, `Gather`, `FfiBuf` | Có một phần: chỉ số của `arena` và khoảng của lời gọi hệ thống phải chứng minh được; `data`, `gather`, byte 0 của `nul` thì không (bảng P4, mục 5) |
| 72 | Chia hoặc lấy dư cho 0; số nhỏ nhất của i64 chia cho -1 | **Có** (D-P103): số chia phải được chứng minh >= 1 hoặc <= -1; phía âm còn cần số chia <= -2 hoặc số bị chia >= -16777216. Trước đó `ratio(10, 0)` biên dịch và trả 72 lúc chạy |
| 73 | Ép float sang int khi NaN hoặc ngoài khoảng | Chặn lúc biên dịch: `i64(x)` từ `f64` là lỗi compile, dùng `i64_sat(x)` (D-P106) |
| 74 | Cấp phát hoặc tăng region vượt giới hạn; `mmap` của OS bị từ chối | **Có** cho phần của chương trình (D-P105): `new(r, n)` cần min <= n <= max, `grow(r, n)` cần 0 <= n và len + n <= max; `max` > 256 MiB bị từ chối. `mmap` của region chỉ xảy ra lúc khởi động (mục 3, lớp C) |
| 75 | Chương trình bị chặn, không luồng nào tiến được | **Chưa kiểm chứng**: không có nghĩa vụ |
| 76 | Chỉ số `CallIndirect` ngoài bảng | **Chưa kiểm chứng**: không có nghĩa vụ; `ruxc` mặc định từ chối mọi chương trình có `call bảng[i]` |
| 77 | `recv_val` khi chưa nhận được giá trị | **Chưa kiểm chứng**: không có nghĩa vụ |
| 78 | Vượt độ sâu gọi hoặc ngân sách stack | Một phần: `@depth(N)` được chứng minh, nhưng tổng độ sâu và ngân sách stack của cả chương trình thì không |

Bảng đầy đủ, có chương trình thử cho từng dòng: mục 5, P4.

Lỗi do ứng dụng (không phải trap của runtime): lỗi I/O (`sys_read`, `sys_write`, `sys_open_at` trả giá trị âm), dữ liệu đầu vào sai, hết bộ nhớ hệ thống, process bị kill từ bên ngoài, mất điện.

### 1.1 Ba lớp lỗi (quyết định 2026-12-27)

Chủ dự án: tránh để app crash vì những lỗi không thuộc chương trình. Mỗi lỗi thuộc đúng một lớp, và mỗi lớp có một cách xử lý:

| Lớp | Gồm | Cách xử lý | Mục tiêu |
|---|---|---|---|
| A. Do chương trình | 70 (vượt `@bound`, `requires`/assert sai), 71, 72, 73, 74 khi `new`/`grow` vượt `max` của chính region, 75 (bị chặn), 76, 77 (`recv_val` không có giá trị), 78 | chứng minh lúc biên dịch là không xảy ra; không chứng minh được thì là lỗi compile | không còn mã nào của lớp này trong chương trình đã build không có `--dev`/`--allow-unverified`. **Chưa đạt**: bảng ở mục 5, P4 ghi mã nào còn tới được |
| B. Từ bên ngoài, báo được | lỗi của mọi lời gọi hệ thống: file, mạng, OS từ chối (`ENOENT`, `EINTR`, `EAGAIN`, `ENOSPC`, `ECONNREFUSED`, ...); dữ liệu vào sai | trả về như giá trị `SysResult`, chương trình bắt buộc xem và **được phép phục hồi** (tạo file, thử lại, báo lỗi rồi chạy tiếp). Dữ liệu vào sai không gây trap vì mọi chỉ số, phép chia, `requires` dùng giá trị đó đều phải được chứng minh, tức là chương trình phải kiểm tra dữ liệu trước | không trap; quy tắc R7' và các giai đoạn Q1 đến Q8 trong `error-handling.md` |
| C. Không phục hồi được | `SIGKILL` (OOM killer của kernel, `kill -9`), mất điện, OS dừng process, lỗi phần cứng, `mmap` lúc khởi động bị từ chối (trước khi `main` chạy) | không chương trình nào xử lý được. Ghi rõ mã thoát và giới hạn (mục 1.2) | tài liệu nói thật cái gì không bảo đảm được |

Ranh giới A/B: `new(r, n)` với `n > max` là lớp A (chương trình tự khai báo `max`), còn OS hết bộ nhớ là lớp C trên Linux (xem mục 3). Lỗi I/O ngắn (`write` ghi ít hơn yêu cầu) không phải lỗi, nó là `Ok(n)`.

### 1.2 Lớp C: mã thoát và giới hạn

| Trường hợp | Process thấy gì | Mã thoát mà shell thấy | Chương trình làm được gì |
|---|---|---|---|
| `SIGKILL` (OOM killer, `kill -9`) | không thấy gì | 137 (128 + 9) | không gì cả, không in được thông báo |
| OS dừng process bằng tín hiệu khác (`SIGTERM`, `SIGINT`, ...) | Rux chưa có cách bắt tín hiệu | 128 + số tín hiệu | chưa có; bắt `SIGTERM` để dừng sạch là việc sau, chưa thiết kế |
| `mmap` lúc khởi động bị từ chối | trap trước `main` | 74 | không gì cả (mục 3) |
| Mất điện, lỗi phần cứng | không thấy gì | không có | dữ liệu đã `write` mà chưa được đĩa ghi xong có thể mất: Rux chưa có lời gọi `fsync` (không có trong `rux/rux.rux` và `doc/rul_isa_card_v1.md`). Ghi bền (`fsync`, đổi tên file nguyên tử) là việc sau |

Mã 128 trở lên chỉ do shell đặt cho process bị tín hiệu giết, không trùng với mã 0 đến 63 của `sys_exit` hay 70 đến 78 của trap.

## 2. Đã kiểm chứng: compiler chặn gì

Chạy `rux/build/ruxc` trên các chương trình thử (thư mục `scratchpad/probe`):

- `while` không có `@bound` và không có `cap DIVERGE`: **bị từ chối**.
- `tab[k]` với `tab` dài 8 và `k` không chứng minh được trong khoảng: **bị từ chối**, có gợi ý `if k < 8` hoặc `requires`.
- Gọi `ratio(10, 0)` khi `ratio` có `requires b != 0`: **bị từ chối**, không chứng minh được đối số.
- `a / b` với `b` không ràng buộc, gọi `ratio(10, 0)` không có `requires`: **biên dịch được**, trả 72 lúc chạy.
- `arena big: u8 ... max 2000000000` (2 GB): **bị từ chối**, `arena max_len bytes exceeds MAX_REGION_BYTES (256 MiB)`.
- `arena small: u8 ... max 1024` và `new(small, 2048)`: **biên dịch được**, trả 74 lúc chạy. Đây là khoảng trống rõ nhất.

Chạy lại ngày 2026-12-27 với `rux/build` dựng từ seed tại `db7227f5` (`rux/bootstrap.sh`, stage 2 bằng stage 3). Đối số lấy từ `sys_argc()`, tức là không biết lúc biên dịch:

| Chương trình | Mặc định | `--allow-unverified` | `--dev` |
|---|---|---|---|
| `ratio(10, n - 1)` với `requires b != 0`, không guard | **bị từ chối**: `call to ratio may not meet its requires` | bị từ chối | build được; lúc chạy `requires` sai thì thoát 63 |
| như trên, với guard `if d > 0 { ratio(10, d) }` và `requires b > 0` | build được | | |
| như trên, với guard `if d != 0 { ratio(10, d) }` và `requires b != 0` | **bị từ chối** | | |
| như trên, với `if d == 0 { return 9 }` rồi `ratio(10, d)` | **bị từ chối** | | |
| `a / b` không có `requires`, gọi với `n - 1` | build được; thoát 72 khi `n - 1 == 0` | build được | build được |

Hai điều rút ra: (1) `requires` không chứng minh được đã là lỗi compile, cả với `--allow-unverified`; (2) guard bằng `!=` không cho ra sự kiện `d != 0` khi `d` có thể âm. Lý do nằm ở D-P81 của `rux-proof.md`: `!=` chỉ được chứng minh "một phía", `n != 0` cùng `n >= 0` cho `n >= 1`, còn khi không biết dấu thì không cho gì. Chương trình phải viết `requires b > 0` hoặc tách hai guard `d > 0` và `d < 0`. Mục 5, P1 ghi việc sửa.

## 3. Đã kiểm chứng: giới hạn bộ nhớ

- Giới hạn cứng: `MAX_REGION_BYTES = 256 MiB` cho mỗi region, kiểm tra lúc biên dịch trong verifier. Mọi yêu cầu cấp phát lớn hơn giới hạn này bị từ chối trước khi chạy.
- Giới hạn của máy và OS **không** được biết lúc biên dịch. Chỉ có thể kiểm tra lúc chạy.
- Đường `mmap` lúc chạy có kiểm tra kết quả: `cg::mmap` trong `rux/x64.rux` (khoảng dòng 5321) gọi `trap_if(..., 74)` khi mmap thất bại. Đường tăng region (`cg::g_rgrow`) cũng dùng `trap_if(..., 74)`.
- Đã kiểm chứng ngày 2026-12-28 (C3 của `chore-plan.md`) việc OS từ chối `mmap`, trên Linux x86_64 với `ulimit -v`: `rux/tests/traps/t74_memory.rux` (stack 64 MiB, hai region 8 MiB) thoát 74 và in dòng `trap 74` khi giới hạn không đủ cho stack, cho region thứ nhất hoặc thứ hai; nằm trong gate `rux/check_traps.sh`. Cũng thử bằng `strace -e inject=mmap:error=ENOMEM`: từng lời gọi `mmap` của `io_threaded` và `chan_region` (cả khối và stack của worker) bị từ chối đều cho 74. Trên WSL trước đây `ulimit -v` không có tác dụng. **Chưa kiểm chứng**: máy hết RAM thật và kernel gửi `SIGKILL` (cần cgroup hoặc máy ảo nhỏ), và Windows, macOS, AArch64.
- ~~Nghi vấn cần xác minh: `cg::mmap(0x4000000, ...)` lúc khởi động (`rux/x64.rux`, khoảng dòng 5388) không có `trap_if` sau lệnh gọi.~~ Đã đọc lại ngày 2026-12-27: `cg::mmap` (khoảng dòng 5321 đến 5333) tự sinh lệnh so sánh kết quả với `-4096` và `trap_if("0x87", 74)` ngay sau `syscall`, nên mọi lời gọi `cg::mmap`, kể cả lời gọi lúc khởi động, đều có kiểm tra. Đóng nghi vấn bằng đọc code, và đã chạy thử (dòng trên).
- Mỗi region được `mmap` một lần lúc khởi động, đủ cho cả `max` của nó, với cờ `0x4022` (private, anonymous, `MAP_NORESERVE`) (vòng lặp khoảng dòng 5400 đến 5417). `new` và `grow` không gọi OS, chỉ so với `max` và dung lượng đã map. Vậy trap 74 sau khi `main` đã chạy chỉ có hai nguồn: chương trình vượt `max` của chính nó (lớp A), hoặc lần `mmap` khi nhận một region qua channel (khoảng dòng 2790, lớp B, xem `error-handling.md` giai đoạn Q5).
- Với overcommit mặc định của Linux và `MAP_NORESERVE`, `mmap` gần như không bao giờ thất bại. Khi máy thật sự hết RAM, kernel giết process bằng `SIGKILL` lúc nó chạm vào trang nhớ: lớp C, không chương trình nào bắt được. Vì vậy ngân sách bộ nhớ khai báo lúc biên dịch (P2) có ích hơn việc biến lỗi `mmap` thành giá trị.

## 4. Mục tiêu

1. Mọi crash có thể dự đoán từ chính chương trình (chia cho 0, chỉ số, vượt giới hạn khai báo, độ sâu gọi) phải bị chặn lúc biên dịch, hoặc được chứng minh là không xảy ra.
2. Các crash không do chương trình quyết định (OS, I/O, mất điện) phải được báo bằng mã thoát và thông báo rõ, không im lặng và không gây hành vi sai.
3. Mỗi loại crash có ít nhất một chương trình thử "phải thất bại" trong `rux/tests/attack/`, với file `.expect` ghi mã kỳ vọng.
4. Lỗi lớp B (mục 1.1) không bao giờ làm chương trình dừng nếu chương trình không chọn dừng: chúng là giá trị `SysResult`, chương trình bắt buộc xem và được phục hồi (`error-handling.md`, R7').

### 4.1 Quyết định về `requires` (2026-12-27)

Chủ dự án quyết định: **một `requires` không chứng minh được tại nơi gọi là lỗi compile.** Lý do của chủ dự án: lỗi lúc biên dịch rẻ hơn nhiều so với lỗi lúc chạy. Nơi gọi sửa bằng một trong hai cách:

- thêm guard trước lời gọi, ví dụ `if b > 0 { ratio(a, b) }`;
- chuyển trách nhiệm lên trên bằng `requires` của chính nó; cuối cùng thì một hàm nào đó phải kiểm tra giá trị, thường là ngay chỗ đọc dữ liệu vào.

Hệ quả:

- Đây cũng là cách chặn 72: thay vì để `a / b` trap, phép chia đòi `b != 0` được chứng minh (P1), và người viết đẩy điều kiện đó ra nơi gọi bằng `requires`.
- Áp dụng cho mọi chế độ build trừ `--dev`. Kiểm tra hôm nay (mục 2): mặc định và `--allow-unverified` đều từ chối; `--dev` build được với kiểm tra lúc chạy (thoát 63) và in cảnh báo "NOT PROVED". Đề xuất giữ `--dev` như vậy vì nó dành cho vòng sửa nhanh, không dùng để phát hành.
- Dữ liệu từ bên ngoài (lớp B) không tự có sự kiện nào, nên mọi giá trị đọc vào phải qua guard trước khi đến một `requires`. Đây chính là cách ngôn ngữ buộc chương trình kiểm tra dữ liệu vào sai, không cần trap.
- Khoảng trống hiện có: guard dùng `!=` (`if d != 0`) chưa được bộ sinh nghĩa vụ hiểu khi `d` có thể âm (mục 2). Nếu không sửa, lời khuyên "thêm guard" sẽ thất bại đúng ở trường hợp phổ biến nhất của 72. Xem P1.

## 5. Các bước

**P0. Đường cơ sở và bộ thử** (xong 2026-12-27)
- `rux/tests/crash/`: mỗi ca một file `.rux` và một `.expect`. `run.sh` build từng ca bằng `ruxc` mặc định (nghĩa vụ chứng minh và proof kernel), như người dùng build, rồi so với `.expect`: `refused TEXT` (ruxc từ chối và stderr có TEXT) hoặc `value V` (build được và `main` trả V). Dòng thứ hai `dev exit N` build lại bằng `--dev` (kiểm tra lúc chạy, không chứng minh) để giữ trong tầm mắt crash mà lời từ chối ngăn được. Khác `rux/tests/attack/`: bộ đó chạy pipeline không có chứng minh.
- Đường cơ sở trước P1 (commit `crash corpus`): 7 chương trình crash vẫn build được (chia cho số chưa chứng minh, MIN / -1, `new` vượt `max`), và 2 lời gọi có guard `if d != 0` / `if d == 0 { return }` bị từ chối. Sau P1: 18 ca, 18 đạt.

**P1. Chặn lúc biên dịch các lỗi đã biết**
- 72 (xong, D-P103): số chia của `/` và `%` nguyên phải được chứng minh khác 0, theo cùng cơ chế với `requires b != 0` (D-P81). MIN / -1 cũng trap 72 nên phía số chia âm cần thêm số chia <= -2 hoặc số bị chia >= -16777216. Phép chia float và vector của pipeline không kiểm tra vì không trap.
- Guard `!=` (xong, D-P104): guard hoặc `requires` `d != 0` không biết dấu giờ cho sự kiện d * d >= 1; số chia và `requires x != 0` ở nơi gọi dùng nó bằng cách chứng minh từng phía (x >= 1, rồi x <= -1). Việc tách hai phía do bộ sinh nghĩa vụ làm, kernel kiểm từng phía. `!=` trong `ensures` và `invariant` cũng có nghĩa vụ và cho sự kiện này (D-P107).
- 74 (xong, D-P105): `new(r, n)` cần min <= n <= max, `grow(r, n)` cần 0 <= n và len + n <= max, đúng như mã máy của RegionNew và RegionGrow kiểm tra. Đầu hàm entry mọi region có đúng min phần tử nên `grow` ở đầu `main` chứng minh được.
- Đã đo ảnh hưởng (mục 6): trên 2623 file `.rux`, 42 chương trình kernel từng nhận giờ bị từ chối; tất cả là ca thử trap/refuse hoặc ca mới của `rux/tests/crash`, trừ `tests/rux/task_block_read` (worker `grow` region của nó; không phải ca bắt buộc chứng minh). Vài chỗ trong `stdlib/zig` và test được thêm guard mà code vốn ngụ ý (danh sách trong D-P105).
- 70 và 78 (xong, D-P109, D-P110): `@bound(N)` và `@depth(N)` phải được chứng minh, không chứng minh được là lỗi compile. Vòng lặp không có `@bound` và đệ quy không có `@depth` cần `cap DIVERGE`. Chỉ chương trình có `DIVERGE` còn có thể gặp 78: `@depth` gần 4096 hoặc khung hàm lớn mà không có `DIVERGE` là lỗi compile từ D-P113 (trước đó vẫn tới 78).
- 73 (xong, D-P106, Nhân chọn cách (b) ngày 2026-12-28): `i64(x)` từ `f64` thành lỗi compile, vì bộ sinh nghĩa vụ không có sự kiện nào về số float; thông báo chỉ sang builtin mới `i64_sat(x)`, không bao giờ trap: NaN cho 0, nhỏ hơn -2^63 cho i64 nhỏ nhất, từ 2^63 trở lên cho i64 lớn nhất, còn lại cắt phần lẻ về phía 0. `i64_sat` hạ xuống các phép so sánh và `If` quanh cùng phép `Cast`, nên ISA và các backend không đổi. `--dev` vẫn giữ `i64(x)` với kiểm tra lúc chạy. 8 chương trình đổi sang `i64_sat` (danh sách trong D-P106), kết quả không đổi. Chưa chặn: `op_Cast` trong code `op_` thô.

**P2. Ngân sách bộ nhớ**
- **Xong ngày 2026-12-28** (D-CH2). `mem N` là một dòng của chương trình, `N` là số byte (số hoặc hằng). `rux` cộng độ dài lớn nhất (tính byte) của mọi region: của chương trình, của mọi module nó dùng (kể cả vùng nhớ của `zig.store`, 32 MiB) và region do compiler tự khai (bản ghi coroutine, ô nháp). Tổng lớn hơn `N` là lỗi compile, thông báo ghi tổng số byte. Không có dòng `mem` thì không kiểm tra gì. `mem` vẫn dùng được làm tên bình thường. Module không được có `mem`.
- Ngân sách **không** tính: stack (64 MiB), ô nhớ runtime, `arena NAME: len N` của mã cột, region đang nằm trong channel, và bản region riêng của mỗi thread worker (thread bắt đầu với region rỗng, tự `new` được tới `max`). Ví dụ hậu quả: `mem 1024` với một region 1024 byte vẫn build được khi 4 worker cùng `new` region đó, tức là tới 5 KiB.
- Test: `mem_exact`, `mem_name`, `err_mem_{over,const,coro,list,module,twice,unknown,word}`.
- Giữ `MAX_REGION_BYTES` như giới hạn cứng.
- Ngân sách không bảo đảm máy có đủ RAM. Nó chỉ giúp chương trình tự khai báo và kiểm tra được mức bộ nhớ tối đa của nó.

**P3. Kiểm chứng đường lỗi lúc chạy** (xong cho file chạy Linux x86_64, 2026-12-27)
- Mọi trap của một file chạy Linux x86_64 nhảy tới một đoạn mã chung (`trap_stub` trong `rux/x6/base.rux`), in một dòng `trap NN: ...` ra stderr rồi thoát với đúng mã đó. Mã 78 giữ nguyên câu cũ. Các đích khác (C2 của `chore-plan.md`, xong ngày 2026-12-28): Windows, aarch64 và wasm in cùng dòng; tier0 in thêm dòng đó sau thông báo của nó và vẫn thoát 1; các trap nằm trong runtime (`rux/rt/sys.S`: 71, 74, 75) trước đây im lặng, nay cũng in. Thư viện `--shared`: trap trong hàm export trả mã làm status và không in gì (stderr là của chương trình chủ); trap trong worker của thư viện in dòng rồi kết thúc process. Gate `rux/check_traps.sh`, chạy ảnh Windows và aarch64 trên Linux x86_64 bằng một bộ nạp và một bộ giả lập nhỏ; chưa chạy trên Windows, macOS, AArch64 thật. 55 golden stderr của `rux/golden/x64` được cập nhật (`X64_UPDATE_STDERR=1 sh rux/check_x64.sh` chỉ nhận stderr mới khi mã thoát và stdout giống golden). Bộ thử `rux/tests/crash` kiểm câu này ở dòng 3 của `.expect`.
- ~~Xác minh `mmap` khởi động có kiểm tra kết quả.~~ Đã có (mục 3). Dòng của trap 74 cũng đã nói cả hai nguyên nhân: "a region would pass its max, or the system refused memory" (`K_TRAP74`, `rux/x6/base.rux`).
- ~~Trap 72 không in thông báo ra stderr.~~ Đã có (`K_TRAP72`): "trap 72: integer division by zero, or the least i64 divided by -1".
- ~~Tìm cách tạo áp lực bộ nhớ thật để kiểm chứng đường 74 do OS.~~ Xong với `ulimit -v` (mục 3).

**P3b. Lỗi lớp B thành giá trị**
- Theo `error-handling.md`: R7' (nhánh `Err` được phục hồi, nhưng phải đọc `e`), rồi chuyển các lời gọi hệ thống sang `SysResult` theo giai đoạn Q1 (R7', đã chọn ngày 2026-12-27, và hằng errno), Q2 (file), Q3 và Q4 (mạng), Q5 (channel và `mmap` khi nhận region).
- Tiêu chí: chương trình thử mở file không tồn tại rồi tạo nó, kết nối bị từ chối rồi thử lại, `EAGAIN` rồi chờ `epoll_wait`, đều chạy tiếp và không có trap.

**P4. Chứng minh** (bảng: xong ngày 2026-12-28, C7 của `chore-plan.md`)

Mỗi dòng đã đối chiếu với code và chạy bằng một chương trình nhỏ trên Linux x86_64. "Đã chứng minh": `ruxc` mặc định chỉ ghi file chạy khi nghĩa vụ đó được proof kernel nhận. "Chỉ lúc chạy": chương trình được nhận là đã chứng minh mà vẫn có thể thoát với mã đó. Ca thử ở `rux/tests/crash`: `c*` bị từ chối, `s*` được nhận và chạy đúng, `o*` được nhận mà vẫn dừng với mã đó (lỗ hổng còn mở hoặc chủ ý).

<!-- trap-codes -->
| Mã | Nguồn | Trạng thái với `ruxc` mặc định | Ca thử |
|---|---|---|---|
| 63 | `requires`, `ensures`, `invariant` sai lúc chạy | **Đã chứng minh**, gồm cả `requires` của `worker fn` ở nơi khởi động nó (D-P112). Dạng không mô hình được (ví dụ so sánh `f64`) thì chương trình bị từ chối. Bản đã chứng minh không còn kiểm tra này lúc chạy | `c63_ens_ne`, `c63_inv_ne`, `c63_worker_spawn`, `c63_worker_async`, `c63_worker_conc`, `c63_worker_group`, `s63_worker_start` |
| 63 | `sys_exit(n)` với n > 63 | Không phải lỗi: mã của chương trình bị kẹp vào 0..63 nên không trùng mã trap, nhưng không phân biệt được với dòng trên | `o63_exit_clamp` |
| 70 | Vòng lặp vượt `@bound(N)` | **Đã chứng minh** (D-P109, D-P115) | `c70_bound_small`, `c70_bound_free`, `s70_bound_forms`, `s70_bound_step`, `s70_bound_key` |
| 70 | Đệ quy vượt `@depth(N)` | **Đã chứng minh** (D-P110) | `c70_depth_small`, `c70_depth_free`, `s70_depth_forms` |
| 70 | Dừng do chương trình tự viết: `std::panic()`, `loop @bound(N) { }` rỗng | Chỉ lúc chạy, **chủ ý** (D-P108): không có nghĩa vụ rằng không tới được | `o70_panic` |
| 70 | `assert_finite` của pipeline gặp NaN hoặc vô cực | **Không còn kiểm tra** (mã x86-64 không có kiểm tra lúc chạy): giá trị đến từ dữ liệu vào | — |
| 71 | Đọc, ghi `region[i]` | **Đã chứng minh** | `c71_index_dev` |
| 71 | Khoảng (vị trí, độ dài) của `sys_*`, `res_*`, `ro`/`mut`/`nul` của `extern`, `col`/`store_col` của `kernel fn` | **Đã chứng minh** | `c71_res_read_range`, `c71_res_write_range` |
| 71 | Đọc khối `data`: `msg[i]` | **Không còn kiểm tra**: `ruxc` nhận chương trình qua `rux --oblig-data`, chế độ này không ghi nghĩa vụ cho chỉ số `data`. Module cũng vậy | — |
| 71 | `nul(r, off, n)` không có byte 0 trong khoảng | **Không còn kiểm tra**: khoảng được chứng minh, byte 0 thì không | — |
| 71 | Chỉ số của `gather` trong pipeline | **Không còn kiểm tra**: chỉ số đến từ dữ liệu vào | — |
| 72 | `/`, `%` nguyên với số chia 0, hoặc i64 nhỏ nhất chia -1 | **Đã chứng minh** (D-P103) | `c72_div_param`, `c72_rem_param`, `c72_min_by_minus1`, `s72_div_guard_ne` |
| 73 | `i64(x)` từ `f64` | **Bị cấm**: luôn là lỗi compile (D-P106); `i64_sat(x)` không trap | `c73_cast_param`, `s73_sat` |
| 74 | `new`, `grow` vượt min..max của region | **Đã chứng minh** (D-P105, D-P111) | `c74_new_param`, `c74_grow_param`, `s74_new_guard`, `s74_worker_spawned` |
| 74 | Hệ thống từ chối bộ nhớ: lúc khởi động, region của một worker, nhận region qua channel | Chỉ lúc chạy: không chứng minh được (lớp C). Nhận region bằng `res_recv`, `res_try_recv` không trap mà trả `Err(ENOMEM)` (C5); `recv`, `try_recv` vẫn trap | `rux/tests/traps/t74_memory.rux` (lúc khởi động), `enomem_recv.rux` (`check_traps.sh`) |
| 75 | Mọi luồng đều chờ (`recv`, `send`, `join`) | **Chưa kiểm chứng**: không có nghĩa vụ, chỉ lúc chạy. `rux` chỉ từ chối `recv` trên channel mà cả chương trình không `send` | `o75_recv_empty`, `o75_send_full` |
| 76 | `call bảng[i]` với `i` ngoài bảng | **Đã chứng minh** (D-P114): `0 <= i < số hàm của bảng`, như chỉ số region; đối số phải thỏa `requires` của mọi hàm trong bảng | `c76_index`, `c76_below`, `s76_guarded`, `c63_table_requires` |
| 77 | `recv_val` khi chưa nhận được giá trị | **Chưa kiểm chứng**: không có nghĩa vụ, chỉ lúc chạy | `o77_no_recv` |
| 78 | Đệ quy không có `@depth` | Cần `DIVERGE` (`cap auto` tự thêm, không cảnh báo). File chạy Linux x86_64 so con trỏ stack trong hàm đệ quy (D-P129): đệ quy quá sâu thoát 78, không segfault. Đích khác: chưa | `memspec_f2_*` |
| 78 | Tổng độ sâu > 4096 khung dù mỗi `@depth` đều đúng | **Đã chứng minh** (D-P113): không có `DIVERGE` thì `vfy` từ chối chương trình có thể mở quá 4096 khung | `c78_depth_chain`, `s78_depth_full` |
| 78 | Tổng khung > 1048576 đơn vị (mỗi khung = số nút của hàm + 72) | **Đã chứng minh** (D-P113): `vfy` tính cả kích thước khung, vòng đệ quy tính theo `@depth(N)` | `c78_frame_units`, `c78_wide_ring`, `s78_wide_leaf` |
| 79 | `+`, `-`, `*` trên `i64` tràn | Chỉ lúc chạy, và chỉ khi build với `x64 --overflow-trap` (mặc định tắt: D-N53, D-N55, `overflow.md`). Tắt thì số quấn vòng, không trap | — |
<!-- end trap-codes -->

`rux/tests/crash/run.sh` (chạy không có đối số) kiểm bảng này: mỗi mã trap trong `rux/x6/base.rux` phải có dòng, mỗi ca được nêu phải tồn tại, mỗi ca `o*` phải có trong bảng. Khi một lỗ hổng được vá, ca `o*` của nó thành đỏ: đổi nó thành `c*` và sửa dòng.

Bảng chỉ đúng cho `ruxc` mặc định. Các cách build khác:

| Cách build | Khác gì |
|---|---|
| `--allow-unverified` | Như mặc định khi chứng minh được. Khi nghĩa vụ không viết được thì vẫn build, mọi mã kiểm lúc chạy. Với chương trình đọc `data` hoặc có `loop`, `switch`, `break`, nó cũng bỏ qua cả lời từ chối của proof kernel (ví dụ chỉ số region sai) |
| `--dev`, `--no-kernel` | Không nghĩa vụ nào; mọi mã kiểm lúc chạy, gồm 63 |
| `--shared` | Thư viện không có nghĩa vụ nên cần `--allow-unverified` |
| File `.rul` | Không có nghĩa vụ, chỉ có `vfy` |

Không thể chứng minh tĩnh: OS từ chối bộ nhớ, bị kill, mất điện (mục 1.2); lỗi I/O là giá trị, không phải trap (P3b). Chưa thử bảng này trên Windows, macOS, AArch64, wasm.

Việc còn mở theo bảng, xếp theo ích lợi:
- 71 của `data`: ghi nghĩa vụ `0 <= i < len(data)`; độ dài là hằng.
- 77: sự kiện "`recv` vừa trả 1" còn đúng tại `recv_val`. 75 cần mô hình cả chương trình (`packages/verify`), chưa thiết kế.

**Bảng P4: nghĩa vụ chưa chứng minh của mỗi tool (N3 B2, đo ngày 2026-12-28)**

Số lấy từ `ruxc --report-all` (N3 B1, `rux/bootstrap.sh`), chạy trên nguồn của từng tool với `--lib=rux`, ví dụ `rux/build/ruxc --report-all --lib=rux rux/asm.rux`. "Chưa chứng minh" là số nghĩa vụ mà kernel `oblig` từ chối. Các cột 71, 72, 74 và `requires` là số lỗi theo loại; 0 nghĩa là đã đếm và không có lỗi loại đó. `—` nghĩa là bộ sinh nghĩa vụ không viết được nghĩa vụ nào, nên không có số; bộ sinh dừng ở lỗi đầu tiên, nên với các dòng này chỉ biết lỗi đầu tiên.

| Tool (nguồn) | Nghĩa vụ | 71 chỉ số, vùng | 72 chia cho 0 | 74 `grow` vượt `max` | `requires` | Chưa chứng minh | Lỗi đầu tiên của bộ sinh (dòng) |
|---|---|---|---|---|---|---|---|
| asm (`rux/asm.rux`) | 1390 | 231 | 3 | 16 | 0 | 250 | |
| vfy (`rux/vfy.rux`) | 1931 | 316 | 2 | 26 | 0 | 344 | |
| x64 (`rux/x64.rux`) | — | — | — | — | — | không đếm | `cap` (30) |
| wasm (`rux/wasm/wasm.rux`) | 311 | 85 | 0 | 5 | 0 | 90 | |
| opt (`rux/opt/opt.rux`) | 245 | 72 | 1 | 5 | 0 | 78 | |
| tier0 (`rux/tier0/tier0.rux`) | — | — | — | — | — | không đếm | `cap` (48) |
| tier2 (`rux/tier2/tier2.rux`) | — | — | — | — | — | không đếm | `cap` (53) |
| link (`rux/tools/link/link.rux`) | 389 | 166 | 0 | 8 | 0 | 174 | |
| decompile (`rux/tools/decompile/decompile.rux`) | 430 | 82 | 0 | 2 | 0 | 84 | |
| cli (`rux/cli.rux`) | — | — | — | — | — | không đếm | `cap` (25) |
| aarch64 (`rux/aarch64.rux`) | — | — | — | — | — | không đếm | `cap` (26) |
| rl_reader (`rux/rl_reader.rux`) | 42 | 9 | 0 | 0 | 0 | 9 | |
| hdr (`rux/hdr/hdr.rux`) | 40 | 10 | 0 | 1 | 0 | 11 | |
| oblig (`rux/proof/oblig.rux`) | — | — | — | — | — | không đếm | hết chỗ của lát chứng minh (17) |
| rux (`rux/rux.rux`) | — | — | — | — | — | không đếm | hết chỗ của lát chứng minh (22) |

Đọc bảng:
- Năm tool có `cap` (x64, tier0, tier2, cli, aarch64) không có nghĩa vụ nào, vì lát chứng minh chưa nhận khai báo `cap`. Số thật chỉ biết sau khi có `cap` trong lát, vì bộ sinh dừng ở lỗi đầu.
- `oblig` và `rux` hết chỗ của lát chứng minh: đây là việc của B4.
- `bootstrap.sh` build các tool này bằng `ruxc --no-kernel` (hoặc bằng seed và `rux`, không qua kernel), nên không tool nào trong bảng được chứng minh hôm nay.
- Kiểm lại: với asm, vfy, wasm, opt, link, decompile, rl_reader và hdr, kernel `oblig` chạy trực tiếp trên cùng file nghĩa vụ báo đúng số lỗi trong bảng; mỗi báo cáo chạy hai lần cho danh sách giống hệt nhau.
- `requires` bằng 0 ở mọi tool: không có lời gọi nào bị từ chối vì `requires` (lớp 70 theo mục 1.1 nếu gặp).

## 6. Rủi ro và câu hỏi mở

- ~~Thay đổi P1 có thể làm nhiều chương trình hiện có bị từ chối.~~ Đã đo cho 72, `!=` và 74 (mục 5, P1). ~~Còn một hạn chế: `std::panic()` của `stdlib/zig` được bộ sinh nghĩa vụ coi là lời gọi có trở về~~ (xong, D-P108: `panic` là `noreturn`, thân là vòng lặp rỗng `loop @bound(1) { }`). Một worker bắt đầu với region mới nhưng cũng có thể được gọi như hàm thường: chỉ worker mà cả chương trình chỉ dùng qua `spawn` mới có sự kiện độ dài 0 lúc bắt đầu (D-P111); ở chỗ khác dùng `new` thay cho `grow`.
- ~~Chữ ký `requires` cho phép chuyển trách nhiệm sang nơi gọi. Cần quyết định: có cho phép `requires` không chứng minh được lúc gọi hay không.~~ Đã quyết định ngày 2026-12-27: không cho phép, đó là lỗi compile (mục 4.1).
- Còn mở: `--dev` có nên từ chối `requires` không chứng minh được không. Đề xuất: không, giữ kiểm tra lúc chạy và cảnh báo như hiện nay.
- Còn mở: bắt `SIGTERM` để dừng sạch (lớp C, mục 1.2), và ghi bền bằng `fsync`. Chưa thiết kế.
- ~~Cú pháp `mem <N>` (P2) là thay đổi ngôn ngữ, cần người phụ trách thiết kế đồng ý.~~ Đã đồng ý (D-CH2) và đã làm.
- (Đã đóng, D-P109) 70, thấy ngày 2026-12-27: vòng lặp có `@bound(N)` sai vẫn build được và trap 70 lúc chạy (`while i < n @bound(3)` với `n` không biết). Chứng minh `@bound` cùng loại việc với 78 (giới hạn đệ quy), nên nên quyết cùng nhau.
- Chưa biết cách kiểm chứng đường OS-refusal (P3) trên máy phát triển. Có thể phải dùng máy ảo hoặc CI.

## 7. Thứ tự đề xuất

P0, rồi P1 cho 72 và 74 cùng với guard `!=` (ít thay đổi nhất, hiệu quả nhất; guard `!=` phải đi cùng 72, nếu không cách sửa được khuyên sẽ thất bại), rồi P3b giai đoạn Q1 và Q2 (lỗi file không còn làm dừng chương trình), rồi P3 cho thông báo stderr. P2 và P1 cho 78 cần quyết định thiết kế trước. Khoảng trống kiểm tra `mmap` lúc khởi động đã đóng (mục 3).
