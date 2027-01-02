# Tràn số nguyên

Ngày 02/01/2027, nhánh `claude/mp-r2-audit`. Tài liệu này ghi hiện trạng và quyết định D-N53. Chưa có phần nào của quyết định được cài đặt.

## Hiện trạng

Đã chạy trên x86-64, build `ruxc` có chứng minh.

| Phép | Bây giờ |
|---|---|
| `+ - *`, `-x`, `+=`, `-=`, `*=` trên `i64` | quấn vòng, không báo. `9223372036854775807 + 1` ra số âm |
| biểu thức hằng `9223372036854775807 + 1` | build được, quấn vòng |
| `+ - *` trên `i8` đến `i32`, `u16` đến `u64`, `u8` | phải chứng minh không tràn, nếu không thì không build (`the value may not fit i32`, `arithmetic may overflow u64`) |
| `wrapping_add`, `wrapping_sub`, `wrapping_mul` | quấn vòng, theo ý người viết |
| `/`, `%` | có nghĩa vụ chứng minh: mẫu khác 0, và không phải số `i64` nhỏ nhất chia `-1` |
| `i64(x)` từ `f64` | có nghĩa vụ chứng minh, hoặc dùng `i64_sat` |

Phần quấn vòng không làm hỏng an toàn bộ nhớ: bộ sinh chỉ giữ sự kiện về một phép tính khi chứng minh được cả hai toán hạng nằm trong ±2^24 (D-M14), và mệnh đề trong `requires`, `ensures`, `invariant` phải chứng minh điều đó (D-P71). Cái hỏng là giá trị: một tổng tiền hay một bộ đếm có thể thành số âm mà chương trình vẫn chạy tiếp.

## D-N53: `i64` tràn thì chương trình dừng

1. `+ - *`, `-x`, `+=`, `-=`, `*=` trên `i64` kiểm tràn lúc chạy và dừng với một mã trap mới (79; 78 đã dùng cho ngăn xếp). Kiểm trong mọi bản build, kể cả bản đã chứng minh.
2. Muốn quấn vòng thì viết `wrapping_add`, `wrapping_sub`, `wrapping_mul` (đã có sẵn).
3. `<<`, `>>`, `&`, `|`, `^` giữ nguyên: đây là phép trên bit, đẩy bit ra ngoài là bình thường.
4. Biểu thức hằng bị tràn là lỗi biên dịch.
5. Kiểu có kích thước giữ nguyên: phải chứng minh.
6. Ngoại lệ: trong `gpu kernel fn` vẫn quấn vòng, vì shader không dừng giữa chừng được.

## Vì sao không bắt chứng minh

- Kernel chỉ viết được hằng tới 2^24 (D-M2), nên không viết được cận ±2^63. Muốn viết phải đổi định dạng nghĩa vụ và lập luận "kernel không tự tràn".
- `i64` là kiểu mặc định. Nếu bắt toán hạng nằm trong ±2^24 thì nhiều khả năng phần lớn code hiện có, kể cả compiler, phải thêm `requires`. Một tổng cộng dồn không có chặn trên thì không chứng minh được.

## Vì sao không giữ quấn vòng

Kết quả sai mà không có dấu hiệu gì. Dừng chương trình là một kết thúc rõ ràng, giống trap 71 mà bản chứng minh vẫn giữ cho block `data`.

## Giá

Thêm một lệnh `jo` sau mỗi phép `+ - *` trên `i64`. Chưa đo.

Có thể bỏ kiểm ở những chỗ bộ sinh đã chứng minh được cận của hai toán hạng. Việc này cần một đường để báo cho bộ sinh mã biết phép nào đã được chứng minh; hiện chưa có.

Một lợi ích có thể có: sau một phép có kiểm tràn mà chương trình còn chạy, kết quả đúng bằng giá trị toán học, nên điều kiện ±2^24 của D-M14 có thể bỏ được cho `+`, `-` và nhân với hằng. Khi đó bớt phải viết `requires`. Cần rà soát kernel trước, chưa làm.

## Các bước

| Bước | Việc | Xong khi |
|---|---|---|
| O1 | Thêm cờ `--overflow-trap` cho x64. Chạy cả bộ test và các gate với cờ này, liệt kê mã cố ý quấn vòng (ứng viên: FNV trong `rl_reader.rux`, các hàm băm, `softf64.rux`) và đổi sang `wrapping_*`. Đo `sha256`, `scan`, `hasher` và thời gian tự build | test và gate qua với cờ, có số đo |
| O2 | Bật mặc định trên x64, rồi `aarch64`, wasm, asm. Cột `i64` theo cùng luật | mỗi backend có test trap 79 |
| O3 | Lỗi biên dịch cho biểu thức hằng bị tràn | có test |
| O4 | Bỏ kiểm ở chỗ đã chứng minh | số đo tốt hơn O2 |
| O5 | Nới D-M14 | rà soát kernel xong |
