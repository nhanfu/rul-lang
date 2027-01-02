# Kế hoạch tương lai: chuyển dần từng phần của lõi Linux sang Rux, theo cách rux-anything

Dropped by the owner on 2027-01-02 (too large). Kept for reference; the port of assemblium (`master-plan.md`, N9) takes its place.

Trạng thái: PLANNED, kế hoạch cho tương lai (2026-12-28). Mục N6 của `doc/design/master-plan.md`. Chưa làm gì; chủ dự án sẽ xem kế hoạch, và việc chỉ bắt đầu sau khi các nhánh đang chờ đã merge. Viết trên `develop` tại `2b9af35`.

Ý của chủ dự án (2026-12-28): viết lại lõi Linux bằng Rux để chứng minh không crash và an toàn bộ nhớ, nhưng **không đánh trực diện**: đi đường vòng như rux-anything, chọn một số chức năng tối ưu được, rồi chuyển dần; chỗ nào cần backend không cần hệ điều hành thì bổ sung theo plan.

## 1. Cách làm

Giống N2 (`rux-anything.md`) và N4 (`rewrite-oss.md`), với dự án đích là cây mã nguồn Linux:

1. Chọn một hàm hoặc một file tự đứng được, ít phụ thuộc vào phần còn lại của kernel, có test sẵn của kernel.
2. Viết bản Rux, chứng minh không crash (lớp A của `crash-proof-plan.md`) và đúng giới hạn bộ nhớ.
3. Thay hàm C bằng hàm Rux qua C ABI, giữ nguyên chữ ký mà phần còn lại của kernel gọi. Một tuỳ chọn `Kconfig` chọn bản C hay bản Rux, nên tắt được ngay.
4. Gate (mục 4). Qua thì giữ, rồi chọn phần tiếp theo, rộng dần.

Không có bước nào viết lại cả một hệ con một lần.

## 2. Ứng viên đầu tiên (cần kiểm lại trên bản kernel được chọn)

Thư mục `lib/` của Linux có nhiều hàm thuần trên buffer, không ngắt, không khoá, không cấp phát. Tên và vị trí dưới đây là theo hiểu biết chung về cây Linux, **chưa đối chiếu** với một bản cụ thể; bước L0 làm việc đó.

| Ứng viên | Vì sao hợp | Test của kernel (cần xác nhận) | Trùng với |
|---|---|---|---|
| CRC (`crc32`, `crc32c`, `crc16`, `crc-t10dif`) | hàm thuần, output so từng bit, có bản tối ưu sẵn để so tốc độ | KUnit của nhóm CRC | |
| `xxhash` | thuần, nóng (dùng trong btrfs, zstd) | test riêng | |
| `lz4` (nén, giải nén) | thuần trên buffer, nóng (zram, squashfs) | test của zram và squashfs, so byte | N4 nếu pilot là lz4 |
| `zlib_inflate`, `zlib_deflate` | thuần trên buffer; zlib là pilot đề xuất của N4 | so byte với bản C | N4 (D-O1) |
| `sort` (heap sort của kernel) | thuần, có hàm so sánh truyền vào | test sort của `lib/` | `examples/sort` đã có `cost` |
| `bitmap`, một phần `string` | thuần, nhiều chỗ gọi | KUnit của bitmap và string | |

Thứ tự đề xuất: CRC trước (nhỏ nhất, thuần nhất, không có con trỏ hàm), rồi `xxhash`, `lz4` hoặc `zlib` (dùng lại kết quả của N4), rồi `sort` và `bitmap` (có con trỏ hàm và nhiều nơi gọi).

Không đụng lúc đầu: scheduler, quản lý bộ nhớ, VFS, mạng, driver, mọi thứ có khoá, ngắt, RCU hay per-CPU. Chúng chỉ được xét khi các phần thuần đã cho thấy Rux nhanh ngang C và tích hợp ổn.

## 3. Rux cần gì

| Cần | Hôm nay | Việc phải làm | Khi nào |
|---|---|---|---|
| Đích tự đứng (freestanding): không runtime, không `mmap`, không system call; bộ nhớ chỉ lấy từ buffer bên gọi đưa vào | mọi chương trình có runtime (`rux/rt/sys.S`), region được `mmap` lúc khởi động, có `trap_stub` gọi `exit` | chế độ `--freestanding`: không region tĩnh nào được `mmap`, chỉ region là tham số buffer của hàm export và mảng trên stack có cỡ cố định; mọi trap của lớp A đã được chứng minh nên không cần đường trap, còn lại thì gọi một hàm do kernel cung cấp (ví dụ `BUG()` hay trả mã lỗi) | trước L1 |
| C ABI export có tham số buffer | `@c_export` chỉ nhận `i64` | đúng việc B2 của `rux-anything.md` (D-RA2); với kernel thêm buffer chỉ đọc và buffer ghi, độ dài là `size_t` | trước L1 |
| File đối tượng (`ET_REL`, `.o`) để Kbuild nối vào | `x64` ghi ELF chạy được hoặc thư viện chia sẻ (`ET_DYN`) | ghi `.o` có bảng ký hiệu và relocation, để nối tĩnh vào `vmlinux` hoặc vào một module `.ko` | trước L1 |
| Quy ước của kernel trên x86_64 | backend dùng thanh ghi và stack theo cách của nó; khối cột dùng AVX2 | không dùng SSE/AVX trong code kernel (hoặc chỉ trong cặp `kernel_fpu_begin`/`kernel_fpu_end` do bên gọi C lo), không dùng red zone, mô hình bộ nhớ `kernel`; gọi gián tiếp phải hợp với IBT (`endbr64`) và retpoline khi bật; `objtool` phải đọc được hàm (khung stack, ORC) | trước L1 |
| Stack nhỏ (kernel x86_64 thường 16 KiB) | `x64` đặt mọi giá trị SSA vào một ô stack 8 byte, nên hàm lớn có khung stack lớn | cấp phát thanh ghi (N3 C2) làm khung nhỏ đi; thêm một gate: khung stack của mỗi hàm Rux dưới một ngưỡng, và độ sâu gọi được chứng minh (mã 78, `crash-proof-plan.md`) | gate từ L1; C2 trước L3 |
| Con trỏ hàm từ C (hàm so sánh của `sort`) | Rux không lưu callback; `CallIndirect` chỉ trong bảng của chính chương trình | hàm `extern` nhận được làm tham số và gọi ngay (không lưu); cần thiết kế riêng | L4 |
| Backend không cần OS (bare metal: ngắt, đọc ghi thanh ghi phần cứng, atomic) | không có; D4 không cho atomic giữa task; ISA v1 đóng băng | **chỉ thêm khi một phần được chọn cần nó.** Các ứng viên ở mục 2 không cần | sau, theo từng phần |

Atomic và rào bộ nhớ là câu hỏi lớn nhất về sau: chúng trái với D4 (không chia sẻ bộ nhớ giữa task) và cần mở ISA. Kế hoạch này không đề xuất thêm chúng; khi một phần cần, phần đó có tài liệu thiết kế riêng.

## 4. Gate của một phần

1. **Test của kernel:** KUnit hoặc selftest của phần đó qua với bản Rux bật, chạy trong QEMU (`tools/testing/kunit/kunit.py run`) với cùng cấu hình.
2. **Output giống từng byte:** trên input của test và input ngẫu nhiên (kiểu held-out của rux-anything), bản Rux và bản C cho cùng output; với CRC, hash, nén là so byte.
3. **Chứng minh:** code Rux qua `ruxc` mặc định ở chế độ `--freestanding`, không `--allow-unverified`.
4. **Tốc độ:** micro-benchmark của chính phần đó (bản C so với bản Rux, cùng máy, có khoá đo như N4) không chậm hơn bản C dùng trong kernel; nếu kernel có bản tối ưu riêng cho kiến trúc (ví dụ CRC bằng lệnh `crc32` hay PCLMUL) thì so với bản đó và ghi rõ.
5. **Tích hợp:** kernel build với `objtool` không cảnh báo mới, khởi động được trong QEMU, và tắt tuỳ chọn `Kconfig` thì trở lại bản C.

## 5. Các bước

| Bước | Việc | Gate | Phụ thuộc |
|---|---|---|---|
| L0 | Chọn bản kernel (ghim commit), đối chiếu danh sách mục 2 với cây thật, ghi test và số đo của bản C | danh sách xác nhận | |
| L1 | Rux: `--freestanding`, tham số buffer, ghi `.o`, quy ước kernel | một hàm Rux nhỏ nối vào một module `.ko` thử, nạp trong QEMU, gọi đúng | N2 B2; N3 A (đo) |
| L2 | `crc32` (hoặc cả nhóm CRC) | gate mục 4 | L1 |
| L3 | `xxhash`, `lz4` hoặc `zlib` | gate mục 4; dùng lại port của N4 | L2; N4 O1; N3 C2 |
| L4 | `sort`, `bitmap` (con trỏ hàm từ C) | gate mục 4 | thiết kế "callback gọi ngay" |
| L5 | xem lại: tiếp tục rộng ra, và phần nào sẽ cần backend không cần OS | báo cáo | L2 đến L4 |

## 6. Thứ tự với các mục khác

Sau N2 và N4: N6 dùng skill rux-anything (N2), tham số buffer (D-RA2), file `.o` và cấp phát thanh ghi (N3 C2), và port lz4 hoặc zlib của N4. Riêng L0 (đọc và chọn) làm được bất cứ lúc nào vì không đổi code.

## 7. Quyết định cho chủ dự án

| Nr | Câu hỏi | Lựa chọn | Đề xuất |
|---|---|---|---|
| D-L1 | Phần đầu tiên | CRC; lz4/zlib; sort | CRC: nhỏ nhất, output so từng bit, không con trỏ hàm |
| D-L2 | Nối vào kernel thế nào | (a) module `.ko` riêng; (b) nối tĩnh vào `vmlinux` thay hàm C, chọn bằng `Kconfig` | (a) để thử, vì nạp và gỡ được không cần build lại kernel; (b) khi gate đã ổn |
| D-L3 | Bản kernel | một bản LTS; bản mới nhất của mainline | một bản LTS, ghim commit, để kết quả lặp lại được |
| D-L4 | Giấy phép của code port | code port từ Linux là tác phẩm phái sinh của code GPL-2.0 | giữ GPL-2.0 cho code port, để ở repo riêng (như D-O5); giấy phép của compiler Rux không đổi |
| D-L5 | Có gửi lên upstream không | chỉ thí nghiệm; đề xuất cho cộng đồng kernel | chỉ thí nghiệm cho tới khi có số đo và chứng minh; gửi đi là việc công khai, cần chủ dự án quyết riêng |
| D-L6 | Atomic, ngắt, thanh ghi phần cứng | thiết kế ngay; chỉ khi một phần cần | chỉ khi một phần được chọn cần, mỗi lần một tài liệu thiết kế |
