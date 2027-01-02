# Đề xuất: vector số nguyên và lệnh SHA cho Rux

Ngày 02/01/2027. Đề xuất. Đã làm: `sha256_try` (mục 3) và `store_le32`, `store_le64`. Kiểu 128 bit: kế hoạch ở `vector128.md`.

## 1. Số đo

256 MiB, trung vị 15 lần, x86-64 4 nhân có SHA-NI, AVX2, AVX-512 (`examples/assemblium/bench.sh`). Giữa các lần chạy số lệch tới khoảng 8%.

| (ms) | SHA-256 | ChaCha20 |
|---|---:|---:|
| Rux | 1034 | 658 |
| `assemblium` (`sha256_compress`, `chacha20_block`) | 1026 | 593 |
| C, `gcc -O2` | 871 | 606 |
| OpenSSL, assembly vô hướng | 670 | 438 |
| OpenSSL, SHA-NI hoặc vector | 186 | 92 |
| chỉ đọc (và ghi) dữ liệu | 36 | 39 |

- So với chính `assemblium`, Rux đã ngang ở SHA-256 và chậm hơn khoảng 1,1 lần ở ChaCha20.
- `chacha20_block` của họ làm một khối mỗi lần bằng SSE2. Số lệnh máy bằng 0,4 lần Rux, nhưng thời gian chỉ nhanh hơn khoảng 10%: các phép trong một khối phải chờ nhau.
- Mức nhanh hơn 5 đến 7 lần là của OpenSSL: lệnh SHA, và nhiều khối song song trên vector rộng.

Vì vậy "gần assembly" có hai đích khác nhau. Đích `assemblium` gần đạt với mã vô hướng. Đích OpenSSL cần lệnh đặc biệt.

## 2. CPU cũ: một quy tắc

- **Lệnh nền** (SSE2 trên x86-64, NEON trên aarch64) máy nào cũng có, dùng thẳng, không cần đường khác.
- **Lệnh mở rộng** (SHA-NI, SSSE3, SSE4.1, AVX2, BMI2) chỉ dùng qua builtin dạng "thử": builtin tự kiểm CPU, làm được thì trả 1, không thì không đụng gì và trả 0. Chương trình phải viết đường thường:

```rux
if sha256_try(h, buf, at) == 0 {
  compress(at)
}
```

Cách này không cần luật chứng minh mới, và không có cách nào gọi nhầm lệnh làm chương trình chết vì `SIGILL`. Cờ CPU đọc bằng `cpuid` ở lần dùng đầu (shared library không có `main`). aarch64 và wasm chưa build được các opcode v1.2, kể cả `sha256_try`; khi thêm vào thì trả 0.

## 3. SHA-256 (đã làm)

`sha256_try(h, r, at) -> i64`: một khối 64 byte tại `r[at]` vào tám từ của `h` (`arena` `i64`). Khoảng đọc, ghi được kiểm lúc chạy ở mọi bản build (trap 71), kể cả bản đã chứng minh, nên không thêm luật chứng minh nào. Phần tử của `h` phải đúng là `i64`: kiểu có khoảng (`u32`, `i32`) bị từ chối. Bộ chứng minh quên mọi ô đã biết của `h` sau lời gọi, như mọi lời gọi.

Opcode `Sha256Try` (0x46, ảnh `.rl` 1.2). Mã máy nằm ở `rux/x6/sha.rux`: `cpuid` một lần (SHA, SSSE3, SSE4.1), rồi `sha256rnds2`, `sha256msg1`, `sha256msg2`. Bộ tối ưu coi nó là lệnh đóng kín.

Đo 256 MiB (`examples/assemblium`): 970 ms xuống 230 ms, OpenSSL 184 ms.

## 4. Vector số nguyên

### 4.1 Việc các kernel cần

| Kernel | Phép |
|---|---|
| ChaCha20 | `u32x4`: đọc, ghi, cộng quấn, xor, quay, xáo lane |
| đổi màu YUV, trộn điểm ảnh | `u8x16`, `i16x8`: mở rộng, nhân, cộng bão hòa, thu hẹp |
| IDCT | `i16x8`, `i32x4`: cộng, trừ, nhân, dịch, xáo |
| quét HTML | so byte, lấy mặt nạ (`find_byte3` đã làm một phần) |

### 4.2 Cách làm

Quyết định D-V1 (`decisions-2027-01.md`) chọn lane 64 byte cho cột `arena` trong `kernel fn`. Các kernel trên thì cần giá trị 128 bit trong `fn` thường, đọc ở chỗ bất kỳ của arena `u8`.

| Cách | Được | Mất |
|---|---|---|
| A. Chỉ làm lane 64 byte đã chốt | một hệ vector duy nhất | mỗi giá trị tốn 4 thanh ghi SSE2; không hợp xáo lane trong một khối |
| B. Thêm kiểu giá trị 128 bit (`u8x16`, `i16x8`, `u32x4`) trong `fn` thường | đúng một thanh ghi; SSE2, NEON, wasm SIMD128 đều có | hai hệ vector |
| C. Mỗi việc một builtin theo vùng (`chacha20_blocks`, `yuv_to_bgra`) | ít sửa front end | không dùng lại được, backend phình |

Đề xuất: **B**, cho phần tính toán ngoài cột dữ liệu; D-V1 giữ nguyên cho cột. Đây là quyết định mới, cần người dùng hoặc luồng điều phối chốt.

Bản đầu chỉ gồm phép SSE2 có sẵn: `load16`, `store16`, `splat`, `add`, `sub`, `and`, `or`, `xor`, `shl`, `shr`, `shuffle32`, `eq`, `movemask`. Phép số nguyên trên lane là phép quấn và mang tên `wrapping_` (theo D-V2). AVX2 đến sau, qua `cpu_has`, khi có số đo cho thấy cần.

### 4.3 Phải sửa gì

Front end (`rux/rx`: kiểu và builtin), opcode `.rl` mới, `vfy` và Tier 0, `x64`, `aarch64`, wasm. `rux/x6/ora.rux` đã cấp `xmm6` đến `xmm15` cho `f64`, nên kiểu 128 bit có thể dùng chung các thanh ghi đó; mười thanh ghi là ít cho nhiều khối ChaCha20 song song.

## 5. Thứ tự

| # | Việc | Cỡ | Được |
|---|---|---|---|
| 1 | `sha256_try` | đã làm | SHA-256 nhanh hơn 4,2 lần (đo) |
| 2 | `store_le32`, `store_le64` | đã làm | ChaCha20 bớt khoảng 6% thời gian (đo) |
| 3 | kiểu 128 bit, phép SSE2 | lớn | điểm ảnh, IDCT, ChaCha20 nhiều khối |
| 4 | AVX2 qua `cpu_has`, AES-NI, PCLMULQDQ | vừa | khi (3) đã đo xong |

Chuyển thêm kernel điểm ảnh (`fb`) trước bước 3 để có số đo thật cho nhóm hưởng lợi nhiều nhất.
