# Kế hoạch: kiểu vector 128 bit trong `fn` thường

Ngày 02/01/2027. Đây là cách B của `simd-builtins.md`. Chưa sửa compiler.

## 1. Đích đo được

256 MiB ChaCha20 trên máy đo (`examples/assemblium/bench.sh`):

| Bản | ms |
|---|---:|
| Rux hôm nay | 616 |
| OpenSSL không vector (`OPENSSL_ia32cap=0:0`) | 405 |
| OpenSSL, 128 bit, bốn khối song song (`OPENSSL_ia32cap=~0x1000000000000000:0`, có SSSE3) | 211 |

Đích: ChaCha20 bốn khối bằng Rux dưới 300 ms. `chacha20_block` của `assemblium` (một khối, SSE2) chỉ được 576 ms, nên một khối mỗi lần không đáng làm.

## 2. Bản đầu có gì

- **Kiểu:** `u32x4` trước. `u8x16`, `i16x8` ở bước sau, theo kernel cần tới.
- **Chỗ dùng:** biến cục bộ (`let`, `var`) trong `fn`. Chưa làm tham số, kết quả trả về, trường record, phần tử arena, hằng toàn cục.
- **Đọc, ghi:** `load_u32x4(r, i)`, `store_u32x4(r, i, v)` trên arena `u8`, 16 byte, chỉ số chứng minh như `load_le64`. Không đòi căn lề (`movdqu`).
- **Phép:** `splat_u32x4(x)`, `u32x4(a, b, c, d)`, `lane(v, k)` (k là số), `wrapping_add`, `wrapping_sub`, `&`, `|`, `^`, `<<`, `>>` với số bit là hằng, `rotr32x4(v, n)`, `shuffle32x4(v, mẫu)` với mẫu là hằng.
- **Lệnh nền:** chỉ SSE2, NEON, wasm SIMD128, nên không cần kiểm CPU. `pshufb` (SSSE3) và `pmulld` (SSE4.1) không thuộc SSE2; nếu cần thì dùng sau `cpu_has`, không đưa vào bản đầu.
- **Tràn:** theo D-V2, phép cộng trừ trên lane phải ghi `wrapping_`. Phép `+` thường trên `u32x4` bị từ chối ở bản đầu.

Không làm: tự vector hoá vòng lặp, lane 64 byte cho cột (kế hoạch riêng ở `arena-arrow-lanes.md`, D-V1 giữ nguyên).

## 3. Phải sửa gì

| Phần | Việc | Chỗ khó |
|---|---|---|
| front end (`rux/rx`) | kiểu mới, builtin, kiểm toán hạng, chỉ số nằm trong arena | kiểu không phải số: cấm nó đi vào record, generic, tham số |
| `.rl` | mã lane `u32 x4` và opcode vector | dùng chung bảng mã lane với `arena-arrow-lanes.md` mục 3.2, chốt bảng trước |
| `vfy` | kiểm kiểu từng opcode, ghi vào arena | |
| proof kernel | không đổi: giá trị vector không có sự kiện nào; chỉ có nghĩa vụ khoảng đọc, ghi | `lane(v, k)` chưa biết khoảng; chương trình tự `&` khi dùng làm chỉ số |
| `x64`, bộ tối ưu (`x6/olow`, `ora`, `oemit`, `olocal`) | lớp thanh ghi vector trong `xmm6` đến `xmm15`, chỗ cất 16 byte | đây là phần lớn nhất: hôm nay mọi chỗ cất là 8 byte |
| `x64`, bộ sinh mã cũ | giá trị vector chiếm hai ô | Windows PE, thư viện có task, `--map` vẫn dùng bộ này |
| `aarch64`, wasm | NEON, SIMD128 | aarch64 chưa có cả opcode v1.2 |
| công cụ | `words.json`, grammar, `rul guide`, formatter | |

Hai điều về x64 hôm nay:

- `x6/ora` đã cấp `xmm6` đến `xmm15` cho `f64`, nên thêm được lớp vector vào cùng bộ cấp phát. Chỗ cất và lệnh nạp, cất phải thành 16 byte.
- Bộ sinh mã cũ đặt mỗi node một ô 8 byte. Cách đề xuất: front end phát thêm một node trống sau mỗi node vector, hai ô liền nhau thành 16 byte, khung hàm không phải đổi. Chưa thử.

## 4. Các bước

Mỗi bước có gate riêng và dừng được ở đó.

| # | Việc | Gate |
|---|---|---|
| V1 | chốt bảng mã lane và opcode; viết vào `rul_spec_v1.md` | người dùng hoặc luồng điều phối duyệt |
| V2 | `u32x4`: `load`, `store`, `wrapping_add`, `^`, `rotr32x4`, qua front end, `.rl`, `vfy`; x64 bộ sinh mã cũ (chậm nhưng đúng) | test từng phép so với bản vô hướng; chương trình cũ cho cùng byte |
| V3 | bộ tối ưu: thanh ghi `xmm`, cất 16 byte | fuzz chương trình ngẫu nhiên, hai bộ sinh mã cho cùng kết quả |
| V4 | `shuffle32x4`, ChaCha20 bốn khối trong `examples/assemblium` | vector RFC 8439; dưới 300 ms |
| V5 | `u8x16`, `i16x8` và một kernel điểm ảnh của `fb` | so với bản vô hướng và bản assembly |
| V6 | aarch64, wasm | cùng test ở V2 |

V2 và V3 là hai việc lớn nhất. V3 chạm `x6/oemit.rux`, file đã sát giới hạn 2000 dòng, nên mã vector nằm ở file mới `x6/ovec.rux`.

### V3 đã làm

- Giá trị `u32x4` không phải vreg. Mỗi giá trị có 16 byte trong khung hàm; `x6/ovec.rux` giữ các giá trị vừa dùng trong `xmm2` đến `xmm5` và những `xmm6` đến `xmm15` không có `f64` nào dùng. Giá trị được cất ngay khi tạo ra, trừ giá trị tạm đọc đúng một lần ngay sau đó. Gặp nhãn, nhảy, lời gọi thì quên hết thanh ghi.
- Vì vậy `x6/ora` và các lượt vô hướng không đổi: với chúng `I_VEC` chỉ là một lệnh đọc chỉ số (hoặc số bit quay). Vòng lặp chỉ phải nạp lại các vector một lần mỗi vòng.
- Đo trên một vòng lặp tám nửa vòng ChaCha (`u32x4`, 100 triệu vòng): bộ sinh mã cũ 5,4 s, bộ tối ưu 0,63 s.
- Chưa làm: giữ vector trong thanh ghi qua nhãn (cần lớp vector trong `x6/ora`), và `shuffle32x4` (V4).

## 5. Rủi ro

- Mười thanh ghi `xmm` là ít cho bốn khối ChaCha20 (16 vector sống cùng lúc). Phải đo xem cất ra stack ăn mất bao nhiêu; nếu nhiều thì cấp thêm `xmm2` đến `xmm5`.
- Hai hệ vector (128 bit ở đây, 64 byte cho cột) phải chung bảng mã, nếu không `.rl` sẽ có hai cách viết cùng một thứ.
- Đích 300 ms là ước đoán từ số của OpenSSL; bản OpenSSL đó dùng `pshufb` để quay, bản SSE2 thuần phải quay bằng hai phép dịch.

## 6. Cần quyết định

Thêm hệ vector thứ hai bên cạnh D-V1 là một quyết định mới. Đề xuất: đồng ý, theo phạm vi ở mục 2.
