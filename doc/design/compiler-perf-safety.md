# Kế hoạch: tốc độ, chất lượng mã sinh ra, và chứng minh không crash cho chính compiler Rux

Trạng thái: PLANNED (2026-12-28). Mục N3 của `doc/design/master-plan.md`. Viết trên `develop` tại `2b9af35`. Đây là "kế hoạch refactor compiler" mà mục 6 của `master-plan.md` hẹn làm sau; chủ dự án yêu cầu ngày 2026-12-28.

Yêu cầu: lên plan refactor toàn bộ compiler, tìm chỗ có vấn đề về performance; chứng minh an toàn bộ nhớ và không crash cho chính compiler; kiểm binary sinh từ `.rl` đã được tối ưu chưa; tìm cách đo performance của từng instruction để tối ưu.

## 1. Đo ngày 2026-12-28 (container Linux x86_64, 4 CPU, `2b9af35`)

| Đo | Kết quả |
|---|---|
| `rux/bootstrap.sh` | 1 phút 38 giây, stage 2 bằng stage 3 (asm 405.004, vfy 557.034, x64 364.714 byte) |
| front end `rux` trên `rux/rux.rux` | **24,6 giây**, ra 2,35 MB `.rul` |
| `asm` trên kết quả đó | 0,55 giây (ảnh `.rl` 2,29 MB) |
| `vfy` | 0,22 giây |
| `x64` | 0,77 giây (ELF 2,55 MB) |
| `ruxc` mặc định (có chứng minh) trên `rux/asm.rux` | từ chối sau 7 giây: `this grow may take the region past its max`, `am/base.rux:34` |
| `ruxc` mặc định trên `rux/vfy.rux` | từ chối sau 11 giây: cùng lỗi, `vf/out.rux:151` |
| benchmark cũ (`/mnt/project-files/duckdb-pipeline/rul-bench/run-100M-stage4-2026-12-17.txt`) | kernel hash viết bằng Rul chạy bằng 0,51 đến 0,67 lần tốc độ bản Zig cùng thuật toán |

Đọc code:
- `rux/x64.rux`, phần đầu file: mọi giá trị SSA và mọi biến local nằm trong một ô 8 byte trên stack; mỗi node nạp toán hạng vào `rax`/`rcx`/`rdx`, tính, rồi ghi kết quả về stack. **Không có cấp phát thanh ghi.** Đây gần như chắc chắn là phần lớn khoảng cách với Zig.
- `rux/opt/opt.rux`: một lượt, gồm bỏ code chết, gộp hằng, và đẩy phép so sánh dùng một lần xuống `If`/`BrIf`. Không có inline, không có gộp biểu thức chung, không có tối ưu vòng lặp.
- Như vậy: front end chiếm khoảng 94% thời gian dịch compiler (không tính chứng minh); và chính compiler, vì được dịch bởi backend không cấp phát thanh ghi, cũng chạy chậm. Sửa backend làm cả chương trình người dùng lẫn compiler nhanh hơn.

Chưa đo: thời gian của bộ sinh nghĩa vụ (`oblig`) và kernel trên từng tool; bộ nhớ đỉnh; profile của front end (container này không có `perf`).

## 2. Mục tiêu và giới hạn

1. **Không crash, có chứng minh:** mọi tool của compiler (`rux`, `asm`, `vfy`, `x64`, `aarch64`, `wasm`, `opt`, `tier0`, `tier2`, `link`, `decompile`, `rul`) build được bằng `ruxc` mặc định, không `--allow-unverified`. Khi đó mọi mã trap lớp A (`crash-proof-plan.md` mục 1.1) được chứng minh không xảy ra trong chính compiler, giống như với chương trình người dùng.
2. **Không crash với mọi input:** input sai làm compiler in lỗi và thoát với mã của nó (1 hoặc 2), không bao giờ trap 70 đến 78.
3. **Nhanh:** thời gian dịch, và tốc độ của mã sinh ra so với C (`-O2`) và Zig (`ReleaseFast`) trên cùng thuật toán.
4. Giữ nguyên: stage 2 bằng stage 3; ISA v1 đóng băng; kernel chứng minh và mô hình Lean không đổi luật, trừ khi có quyết định riêng.

## 3. Giai đoạn A: đo trước, sửa sau

Chủ dự án muốn: đúng trước, tối ưu sau; tối ưu ca nhỏ trước rồi mới dữ liệu lớn. Nên giai đoạn A chỉ dựng công cụ đo và đường cơ sở.

| Bước | Việc | Gate |
|---|---|---|
| A1 | `tools/perf/compile/run.sh`: thời gian và bộ nhớ đỉnh của từng tầng (`rux`, `oblig`, kernel, `asm`, `vfy`, `opt`, `x64`) trên một bộ cố định: 5 chương trình nhỏ, `examples/`, và các tool của compiler. Ghi ra `doc/design/perf-baseline.md` cùng commit và máy | chạy hai lần liền, chênh dưới 5% |
| A2 | Bản đồ node sang mã máy: `x64` ghi thêm (khi có cờ) một file bên cạnh: khoảng địa chỉ của mỗi node `.rl`. `rux` đã ghi `# file.rux:LINE` trước mỗi câu lệnh, nên ghép lại được: địa chỉ, node, dòng `.rux` | với 10 chương trình, mỗi byte của `.text` thuộc đúng một node hoặc vùng runtime đã đặt tên |
| A3 | `rul prof`: chạy chương trình dưới `perf record` (Linux), gom mẫu theo node và theo dòng `.rux` qua bản đồ A2. Không có `perf` thì dùng `valgrind --tool=callgrind` | trên một chương trình có một vòng lặp nóng đã biết, dòng đó đứng đầu bảng |
| A4 | Đo từng opcode (micro): với mỗi opcode của ISA dùng được trên x64, sinh một chương trình lặp opcode đó theo hai kiểu: chuỗi phụ thuộc (đo độ trễ) và độc lập (đo thông lượng); đo chu kỳ trên một lần bằng `perf stat` hoặc `SysClockGettime`; cùng phép đo cho C `-O2`. Thêm số lệnh máy sinh ra cho mỗi node, lấy từ A2 | bảng `opcode, chu kỳ Rux, chu kỳ C, tỉ lệ, số lệnh máy`; chạy lại cho cùng số trong 5% |
| A5 | Bộ benchmark mã sinh ra: các kernel của `rul-bench` (hash, cột f64), `examples/sort`, `examples/join`, và chính compiler (thời gian `asm` trên `rux.rul` là một benchmark thật, 2,3 MB input). Mỗi cái có bản C hoặc Zig tham chiếu (nhánh `rux-zig-oracle` có sẵn một phần) | số trung vị và p95 từ mẫu thô, có lệnh chạy lại |
| A6 | Profile front end `rux` trên `rux.rux` bằng A3: 24,6 giây đi đâu | danh sách 10 hàm tốn nhất, mỗi hàm một dòng lý do |

## 4. Giai đoạn B: chứng minh không crash cho chính compiler

| Bước | Việc | Gate |
|---|---|---|
| B1 | `ruxc --report-all`: không dừng ở nghĩa vụ đầu tiên bị từ chối mà liệt kê hết, theo file và theo loại (71, 72, 74, `requires`, ...) | trên `asm.rux` ra đủ danh sách; cùng danh sách hai lần |
| B2 | Bảng đầu: số nghĩa vụ chưa chứng minh của mỗi tool. Ghi vào `crash-proof-plan.md` (bảng P4 mà P4 đang cần) | |
| B3 | Sửa theo thứ tự tool nhỏ trước: thêm guard hay `requires` đúng như code vốn ngụ ý, giống cách D-P105 đã làm với `stdlib/zig`. Không đổi hành vi: một `grow` có thể vượt `max` trở thành một lỗi in ra và thoát 1 (input quá lớn là lỗi của input, lớp B) | mỗi tool: build bằng `ruxc` mặc định; mọi gate của `gates.md` cho cùng số |
| B4 | Chỗ kernel hết dung lượng (`learn-from-blood.md` 6.1 ghi `rux.rux` báo `NOT VERIFIED` vì hết chỗ của lát chứng minh): chia nghĩa vụ theo module, hoặc nâng giới hạn có lý do | `rux.rux` qua kernel |
| B5 | Fuzz compiler: input sinh ngẫu nhiên và biến thể của `rux/tests` đưa vào từng tool; mọi lần chạy phải thoát 0, 1 hoặc 2, không bao giờ 63 hay 70 đến 78 | 1 triệu input mỗi tool, không trap. Đây là gate "không crash" đo được, bổ sung cho chứng minh (chứng minh không phủ lớp C) |
| B6 | Phần còn phải tin, ghi rõ: seed nhị phân (`rux/seed`), runtime `rux/rt/sys.S` (2.128 dòng assembly, không được chứng minh), kernel và mô hình Lean, tính đúng của backend (mã máy làm đúng điều `.rl` nói). Cho phần cuối: so sánh Tier 0 với native trên chương trình sinh ngẫu nhiên (`learn-from-blood.md` mục 5, fuzz giữa các backend) | danh sách trong `crash-proof-plan.md`; fuzz giữa backend chạy trong CI |

Mục tiêu 1 là bảo đảm an toàn bộ nhớ của compiler: mọi truy cập region đều đã được chứng minh trong khoảng (71), mọi `grow` trong `max` (74). Rux không có con trỏ heap nên không có use-after-free hay double free theo nghĩa của C; thẻ của arena đã có chứng minh Lean (`rux-allocator.md` mục 7).

## 5. Giai đoạn C: làm nhanh, ca nhỏ trước

Chỉ bắt đầu khi A có đường cơ sở. Mỗi thay đổi có số trước và sau từ A1, A4, A5.

| Bước | Việc | Vì sao | Gate |
|---|---|---|---|
| C1 | Sửa điểm nóng của front end mà A6 tìm ra (ví dụ tìm kiếm tuyến tính trong bảng tên, nếu có) | 94% thời gian dịch | `.rul` ra giống byte; thời gian `rux` trên `rux.rux` giảm, con số ghi lại |
| C2 | Cấp phát thanh ghi trong `x64`: linear scan trên các giá trị của một hàm; giá trị chỉ dùng trong một khối cơ bản ở lại thanh ghi; ô stack chỉ cho giá trị bị đẩy ra | mọi node hôm nay ghi và đọc stack | mọi gate hành vi (`check_x64`, `rul test`, `check_bench`) giống; stage 2 bằng stage 3; byte của golden x64 đổi, cần chủ dự án duyệt (D-C2) |
| C3 | `opt`: inline hàm nhỏ, gộp biểu thức chung, đưa phép tính bất biến ra ngoài vòng lặp, bỏ kiểm tra biên đã được chứng minh (kernel đã chứng minh nên kiểm lúc chạy là thừa) | | như trên, và bảng A4 |
| C4 | Cùng việc cho `aarch64` và `wasm` khi x64 đã xong | | |
| C5 | Refactor cấu trúc: những phần lặp giữa các backend (đọc ảnh, bảng nhảy, ghi ELF) thành module chung, theo cách `rux-refactor.md` và `module-state.md` đã làm | dễ sửa hơn, không phải để nhanh | output giống byte |

Ngưỡng đề xuất để gọi là "đã tối ưu": trên bộ A5, mã Rux không chậm hơn C `-O2` quá 1,5 lần ở trung vị, và không opcode nào trong A4 chậm hơn C quá 2 lần. Con số do chủ dự án quyết (D-C3).

## 6. Thứ tự và phụ thuộc

A trước mọi thứ (N1, N2, N4 đều cần số của A). B chạy song song với A và tiếp tục `crash-proof-plan.md` (P4 cần đúng bảng của B2). C sau A, và C1 trước C2 (ca nhỏ trước). N4 (viết lại sqlite) chỉ có ý nghĩa sau C2, vì trước đó số đo chủ yếu phản ánh việc thiếu cấp phát thanh ghi.

## 7. Quyết định cho chủ dự án

| Nr | Câu hỏi | Lựa chọn | Đề xuất |
|---|---|---|---|
| D-C1 | Thứ tự so với mục 6 của master plan cũ (nay ở `plan-history.md`) ("refactor compiler làm cuối") | (a) giữ: refactor làm cuối; (b) đo (A) và chứng minh (B) làm ngay, tối ưu (C) sau các việc đang mở | (b): đo và chứng minh không đổi code sinh ra, và N1, N2, N4 cần chúng |
| D-C2 | Golden byte của `x64` đổi khi có cấp phát thanh ghi | (a) chấp nhận đổi, gate chỉ so hành vi; (b) giữ backend cũ làm chế độ riêng | (a), kèm fuzz giữa Tier 0 và native (B6) thay cho so byte |
| D-C3 | Ngưỡng "đã tối ưu" | như mục 5, hoặc số khác | 1,5 lần C ở trung vị, 2 lần cho từng opcode |
| D-C4 | Máy đo | container CI; máy Linux của chủ dự án | máy Linux của chủ dự án cho số công bố (có `perf`, CPU cố định); CI chỉ để phát hiện chậm đi |
| D-C5 | Một input quá lớn làm `grow` vượt `max` trong compiler | (a) lỗi in ra, thoát 1; (b) tăng `max` | (a): đúng lớp B, input là dữ liệu từ bên ngoài |

## 8. Trạng thái 2027-01-02 (trên `claude/master-plan-next`)

| Bước | Trạng thái | Đo hoặc bằng chứng |
|---|---|---|
| A1, A5, A6, A2, A3 | DONE | |
| B1, B2 | DONE | `ruxc --report-all` |
| B3 | MỘT PHẦN | `ruxc` mặc định build được `vfy.rux`, `wasm.rux` và từ 2027-01-02 `asm.rux`, `opt.rux` (cả 1458 nghĩa vụ; chỉ số đi qua `base::ix` hoặc guard tại chỗ, `grow` qua `base::grow_*`; cùng output byte, chậm hơn khoảng 55 ms khi dịch `.rul` 3 MB của compiler, 83 ms thành 140 ms); `opt` grow log và output không quá 2^24 phần tử; `rux.rux` hết chỗ của lát chứng minh. Một lỗi của bộ sinh (`var x` không có giá trị làm hỏng mọi nghĩa vụ) đã sửa 2027-01-02, nên giờ đếm được: `x64` 4029, `tier0` 345, `tier2` 220, `aarch64` 135 nghĩa vụ chưa chứng minh; `cli` có hằng quá 2^24 |
| B4 | CÒN MỞ | Thêm một chỗ hẹp: kernel chỉ nhận hằng số đến 2^24 = 16.777.216 (`LIMIT` trong `rux/proof/oblig.rux`), nên không chứng minh được `grow` của region có `max` 268.435.456 (bốn chỗ của `opt.rux`). Nâng giới hạn này là đổi kernel tin cậy; chưa làm |
| B5 | DONE một phần | `rux/fuzz_tools.py` và gate `rux/check_fuzz.sh`. 40.000 lượt mỗi tool (`rux`, `asm`, `vfy`, `x64`, `wasm`), và 30.000 đến 40.000 lượt trên bản build có `x64 --checks` của `rux`, `asm`, `vfy`: tìm ra một lỗi sập của `rux` (đọc token trước đầu file khi kiểm arena `on gpu`), đã sửa, test `rux/tests/gpu/err_first_token.rux`. Chưa đạt 1 triệu input mỗi tool |
| B6 | DONE | mục 9 |
| C1 | DONE | front end dịch `rux.rux` mất 0,5 giây (mục 1 đo 24,6 giây) |
| C2 | DONE | `x64` có backend tối ưu với cấp phát thanh ghi linear scan (`rux/x6/ora.rux`) |

Chưa sửa, tìm được khi fuzz theo chuỗi (`fuzz_tools.py --tool chain`: chương trình `rux` nhận thì `asm`, `vfy`, `x64` phải nhận). Không phải lỗi sập, chương trình vẫn bị từ chối, nhưng lỗi ra từ `asm` hoặc `vfy` nên không có dòng nguồn:
- tên trong `data` trùng từ khoá (`f64`) thì `asm` từ chối;
- tên arena hay hằng trùng một số từ, và `/` trong hằng của `data`, thì `asm` từ chối;
- `entry fn` có tham số, đọc local chưa gán, chỉ số hằng ngoài `max`, thiếu `cap`: `vfy` từ chối.

## 9. Phần phải tin (B6)

Những thứ không được chứng minh, và cái đứng ra kiểm thay:

| Thành phần | Vì sao phải tin | Cái kiểm nó |
|---|---|---|
| seed nhị phân `rux/seed` | bootstrap bắt đầu từ nó | stage 2 bằng stage 3 |
| runtime `rux/rt/sys.S` | assembly, không được chứng minh | `check_traps.sh`, `check_verify.sh`, test channel và task |
| kernel `rux/proof/oblig.rux` và các giới hạn của nó | nó là thứ quyết định nghĩa vụ đúng | bộ kiểm chéo Python (`tools/crosskernel`) và mô hình Lean |
| bộ sinh nghĩa vụ (`rux/rx/ob*.rux`) | kernel chỉ kiểm nghĩa vụ được viết ra | test tấn công `rux/tests/attack`, `tests/crash` |
| backend (`x64`, `aarch64`, `wasm`) | mã máy phải làm đúng điều `.rl` nói | golden hành vi, Tier 0 so với native; fuzz giữa các backend chưa có |
| `vfy` | cổng cuối trước backend; backend tin ảnh đã qua `vfy` (x64 có thể sập trên ảnh hỏng chưa qua `vfy`) | `check_vfy.sh`, fuzz B5 |
