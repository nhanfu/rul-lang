# Kế hoạch: chứng minh không crash với các lỗi kiểm soát được

Trạng thái: đề xuất. Chưa có thay đổi compiler nào. Chỉ mục các việc đang mở: `doc/design/master-plan.md`. Đường dẫn theo bố cục hiện tại của `develop` (`rux/`, `doc/`). Tài liệu này tổng hợp các loại crash, cái Rux đã chặn lúc biên dịch, khoảng trống đã kiểm chứng, và các bước để thu hẹp khoảng trống đó.

## 1. Các loại crash

Trap do runtime (mã đóng băng trong `doc/rul_spec_v1.md`, mục "ISA trap exit codes"):

| Mã | Nguyên nhân | Chặn lúc biên dịch hiện nay? |
|---|---|---|
| 70 | Vòng lặp vượt `@bound`; `AssertContract` (`requires`/assert) sai lúc chạy; vượt `DepthBound` | Có: vòng lặp không có `@bound` bị từ chối. Điều kiện sai lúc chạy thì không |
| 71 | Chỉ số ngoài `region`, `ConstData`, `Gather`, `FfiBuf` | Có một phần: chỉ số không chứng minh được là trong khoảng bị từ chối |
| 72 | Chia hoặc lấy dư cho 0 | **Không.** `ratio(10, 0)` biên dịch và trả 72 lúc chạy |
| 73 | Ép float sang int khi NaN hoặc ngoài khoảng | Chưa kiểm chứng |
| 74 | Cấp phát hoặc tăng region vượt giới hạn; `mmap` của OS bị từ chối | Một phần: `max` > 256 MiB bị từ chối. `new(r, n)` với `n > max` **không** bị chặn |
| 75 | Chương trình bị chặn, không luồng nào tiến được | Chưa kiểm chứng |
| 76 | Chỉ số `CallIndirect` ngoài bảng | Chưa kiểm chứng |
| 78 | Vượt độ sâu gọi hoặc ngân sách stack | Không. Chỉ kiểm tra lúc chạy |

Lỗi do ứng dụng (không phải trap của runtime): lỗi I/O (`sys_read`, `sys_write`, `sys_open_at` trả giá trị âm), dữ liệu đầu vào sai, hết bộ nhớ hệ thống, process bị kill từ bên ngoài, mất điện.

## 2. Đã kiểm chứng: compiler chặn gì

Chạy `rux/build/rulc` trên các chương trình thử (thư mục `scratchpad/probe`):

- `while` không có `@bound` và không có `cap DIVERGE`: **bị từ chối**.
- `tab[k]` với `tab` dài 8 và `k` không chứng minh được trong khoảng: **bị từ chối**, có gợi ý `if k < 8` hoặc `requires`.
- Gọi `ratio(10, 0)` khi `ratio` có `requires b != 0`: **bị từ chối**, không chứng minh được đối số.
- `a / b` với `b` không ràng buộc, gọi `ratio(10, 0)` không có `requires`: **biên dịch được**, trả 72 lúc chạy.
- `region big: u8 ... max 2000000000` (2 GB): **bị từ chối**, `region max_len bytes exceeds MAX_REGION_BYTES (256 MiB)`.
- `region small: u8 ... max 1024` và `new(small, 2048)`: **biên dịch được**, trả 74 lúc chạy. Đây là khoảng trống rõ nhất.

## 3. Đã kiểm chứng: giới hạn bộ nhớ

- Giới hạn cứng: `MAX_REGION_BYTES = 256 MiB` cho mỗi region, kiểm tra lúc biên dịch trong verifier. Mọi yêu cầu cấp phát lớn hơn giới hạn này bị từ chối trước khi chạy.
- Giới hạn của máy và OS **không** được biết lúc biên dịch. Chỉ có thể kiểm tra lúc chạy.
- Đường `mmap` lúc chạy có kiểm tra kết quả: `cg::mmap` trong `rux/x64.rux` (khoảng dòng 5321) gọi `trap_if(..., 74)` khi mmap thất bại. Đường tăng region (`cg::g_rgrow`) cũng dùng `trap_if(..., 74)`.
- **Chưa kiểm chứng** việc OS từ chối `mmap` thật sự. Thử `ulimit -v 16384` (16 MiB) trên WSL: chương trình có region 128 MiB vẫn chạy và trả đúng kết quả. Python cũng mmap 64 MiB thành công dưới cùng giới hạn, nên môi trường WSL này không áp giới hạn địa chỉ. Chưa có cách nào tạo áp lực bộ nhớ thật trên máy này (cần cgroup hoặc quyền root).
- Nghi vấn cần xác minh: `cg::mmap(0x4000000, ...)` lúc khởi động (`rux/x64.rux`, khoảng dòng 5388) không có `trap_if` sau lệnh gọi. Nếu mmap này thất bại, chương trình sẽ không báo lỗi. Cần đọc lại và kiểm chứng.

## 4. Mục tiêu

1. Mọi crash có thể dự đoán từ chính chương trình (chia cho 0, chỉ số, vượt giới hạn khai báo, độ sâu gọi) phải bị chặn lúc biên dịch, hoặc được chứng minh là không xảy ra.
2. Các crash không do chương trình quyết định (OS, I/O, mất điện) phải được báo bằng mã thoát và thông báo rõ, không im lặng và không gây hành vi sai.
3. Mỗi loại crash có ít nhất một chương trình thử "phải thất bại" trong `rux/tests/attack/`, với file `.expect` ghi mã kỳ vọng.

## 5. Các bước

**P0. Đường cơ sở và bộ thử**
- Gom các chương trình thử trong `scratchpad/probe` và `examples/crash/ledger_crash.rux` vào `rux/tests/attack/`, mỗi loại một file, kèm `.expect`.
- Thêm một script chạy toàn bộ và ghi mã thoát, số byte đầu ra, và stderr.
- Ghi nhận trạng thái hiện tại (bảng mục 2) làm đường cơ sở.

**P1. Chặn lúc biên dịch các lỗi đã biết**
- 72: yêu cầu divisor của `/` và `%` được chứng minh khác 0, theo cùng cơ chế với chỉ số mảng. Có thể dùng `requires` hoặc guard `if b != 0`.
- 74: `new(r, n)` với `n` là hằng số lớn hơn `max` bị từ chối. Với `n` không phải hằng, yêu cầu chứng minh `n <= max`.
- 78: yêu cầu độ sâu đệ quy có `@bound`, tương tự vòng lặp. Đây là thay đổi lớn nhất, cần kiểm tra lại với `DepthBound` và `StaticCostSummary` đã có.
- 73: chỉ ép kiểu float sang int khi có điều kiện đã chứng minh, hoặc yêu cầu guard.

**P2. Ngân sách bộ nhớ**
- Thêm khai báo ngân sách cho chương trình, ví dụ `mem <N>`, và kiểm tra lúc biên dịch: tổng `max` của mọi region không vượt ngân sách.
- Giữ `MAX_REGION_BYTES` như giới hạn cứng.
- Ngân sách không bảo đảm máy có đủ RAM. Nó chỉ giúp chương trình tự khai báo và kiểm tra được mức bộ nhớ tối đa của nó.

**P3. Kiểm chứng đường lỗi lúc chạy**
- Xác minh `mmap` khởi động có kiểm tra kết quả. Nếu không, thêm `trap_if(..., 74)` và một bài thử.
- Trap 72 hiện không in thông báo ra stderr, còn trap 78 có. Đề xuất in thông báo cho mọi trap, nhất quán với các mã khác.
- Tìm cách tạo áp lực bộ nhớ thật để kiểm chứng đường 74 do OS: cgroup hoặc máy ảo có RAM nhỏ. Nếu không làm được, ghi rõ là chưa kiểm chứng.

**P4. Chứng minh**
- Mục tiêu: `rulc` chỉ cho ra file chạy khi mọi nghĩa vụ chứng minh (`oblig`) được chứng minh. Hiện `rulc` có cơ chế này cho `--proved`, nhưng phạm vi nó bao phủ chưa được liệt kê đầy đủ. Cần lập bảng: mã trap nào có nghĩa vụ chứng minh, mã nào chỉ kiểm tra lúc chạy.
- Ghi rõ trong tài liệu những gì được chứng minh là không xảy ra, và những gì không thể chứng minh tĩnh (I/O, OS, mất điện, kill).

## 6. Rủi ro và câu hỏi mở

- Thay đổi P1 có thể làm nhiều chương trình hiện có bị từ chối. Cần chạy lại `rux/check_rux*.sh` và các bộ thử trong `rux/tests/` để đo mức ảnh hưởng trước khi bật.
- Chữ ký `requires` cho phép chuyển trách nhiệm sang nơi gọi. Cần quyết định: có cho phép `requires` không chứng minh được lúc gọi hay không.
- Cú pháp `mem <N>` (P2) là thay đổi ngôn ngữ, cần người phụ trách thiết kế đồng ý.
- Chưa biết cách kiểm chứng đường OS-refusal (P3) trên máy phát triển. Có thể phải dùng máy ảo hoặc CI.

## 7. Thứ tự đề xuất

P0, rồi P1 cho 72 và 74 (ít thay đổi nhất, hiệu quả nhất), rồi P3 để đóng khoảng trống kiểm tra `mmap`. P2 và P1 cho 78 cần quyết định thiết kế trước.
