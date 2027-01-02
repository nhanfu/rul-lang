# Tràn số nguyên

Ngày 02/01/2027, nhánh `claude/mp-r2-audit`. Tài liệu này ghi hiện trạng, quyết định D-N53 và kết quả bước O1. O1 đã cài: `x64 --overflow-trap`, mặc định tắt. Ngoài cờ này, hiện trạng dưới đây vẫn đúng.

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

Thêm một lệnh `jo` sau mỗi phép `+ - *` trên `i64`, và bộ tối ưu phải bỏ một số phép viết lại. Số đo ở mục "Kết quả O1".

Có thể bỏ kiểm ở những chỗ bộ sinh đã chứng minh được cận của hai toán hạng. Việc này cần một đường để báo cho bộ sinh mã biết phép nào đã được chứng minh; hiện chưa có.

Một lợi ích có thể có: sau một phép có kiểm tràn mà chương trình còn chạy, kết quả đúng bằng giá trị toán học, nên điều kiện ±2^24 của D-M14 có thể bỏ được cho `+`, `-` và nhân với hằng. Khi đó bớt phải viết `requires`. Cần rà soát kernel trước, chưa làm.

## Các bước

| Bước | Việc | Xong khi |
|---|---|---|
| O1 | Cờ `--overflow-trap` cho x64 (`rux/x6/ovf.rux`), chạy test với cờ, liệt kê chỗ cố ý quấn vòng, đo giá | XONG, kết quả ở dưới |
| O2 | Đánh dấu phép `wrapping_*` (D-N54), đổi các chỗ trong danh sách sang `wrapping_*`, thêm thông báo cho trap 79, rồi bật mặc định trên x64, sau đó `aarch64`, wasm, asm. Cột `i64` theo cùng luật | toàn bộ test và gate qua khi bật; mỗi backend có test trap 79 |
| O3 | Lỗi biên dịch cho biểu thức hằng bị tràn | có test |
| O4 | Bỏ kiểm ở chỗ đã chứng minh | số đo tốt hơn O2 |
| O5 | Nới D-M14 | rà soát kernel xong |

## Kết quả O1

### Cách dùng và phạm vi

`x64 --overflow-trap`: `+ - *` trên `i64` bị tràn thì thoát với mã 79, chưa in thông báo. Cờ áp dụng cho cả bộ sinh mã thường và bộ tối ưu. Ở bộ tối ưu, phép được kiểm không còn đổi thành `lea` hoặc `shl`, không được kéo ra khỏi vòng lặp hay chạy trước nhánh, và vòng lặp chứa nó không gộp thành lệnh khối.

Khi kèm `--map`, trước trap có một điểm dừng (`int3`) để tìm dòng bằng gdb.

Chưa kiểm: phép trên cột và trong kernel, các backend khác, `--shared` và `--sched`. `u64` đi cùng lệnh máy với `i64`, nên một giá trị `u64` từ 2^63 trở lên có thể bị trap nhầm; chưa gặp trường hợp nào.

Bộ tối ưu vẫn được bỏ một phép tính không ảnh hưởng tới giá trị nào, ví dụ `(y * z) * 0`. Khi đó chương trình không trap nhưng cũng không giữ giá trị sai. So 2500 chương trình ngẫu nhiên với một bản tham chiếu: không có kết quả sai, 701 trap đúng chỗ, 13 trường hợp không trap thuộc loại này (chạy riêng, không nằm trong repo).

### D-N54: phân biệt `wrapping_*`

Front end hạ `wrapping_add`, `wrapping_sub`, `wrapping_mul` thành đúng lệnh `Add`, `Sub`, `Mul` như phép thường, nên với cờ bật chúng cũng trap. Vì vậy O1 không đổi mã nào sang `wrapping_*`. Quyết định: O2 đặt một bit đánh dấu trên node `Add`/`Sub`/`Mul` cho phép quấn vòng, không thêm opcode. `wrapping_mul` trên `u32` cũng cần bit này vì tích có thể quá 2^63.

### Test

`rul test rux/tests/rux` với chương trình được build bằng cờ: 1185 qua, 190 lỗi ở 156 file. Cả 156 file đều dừng ở trap 79. Không cờ: 1375 qua.

### Chỗ cố ý quấn vòng

Compiler (31 chỗ; tìm bằng cách build `rux`, `asm`, `vfy`, `x64`, `oblig` có kiểm, cho dịch chính các công cụ và 1180 file test, ghi lại mọi chỗ tràn rồi chạy tiếp):

| Loại | Chỗ |
|---|---|
| Hàm băm (FNV và băm bảng) | `am/base.rux:486, 489`; `am/out.rux:513, 523, 527`; `vf/errs.rux:625, 633`; `x6/olocal.rux:87` |
| Đọc và in số ở hai đầu của `i64` | `am/base.rux:931`; `vf/out.rux:198` |
| Số học không dấu trên `i64` | `x6/odiv.rux` (13 phép, dòng 16 đến 104); `vf/ctl.rux:1047` (`smul`) |
| Gộp hằng tính ra giá trị quấn vòng | `x6/oopt.rux:72, 75, 87` |
| Popcount | `zig/bits.rux:5` |

Danh sách này chỉ gồm những chỗ mà đầu vào trên đi tới.

Thư viện và test (chỗ tràn trong các chương trình test bị trap):

| Loại | Hàm |
|---|---|
| Băm và số ngẫu nhiên | `lib::trace::{mix,next}`, `zig::auto_key::hash_i64`, `zig::string_map::str::hash`, `zig::random::{next,split,int_range_*,uint_less_than}` |
| Mẹo bit | `zig::bits::{count,below,trailing_zeros}`, `rux::zmath::is_normal` |
| `u64` và số lớn dựng trên `i64` | `zig::u64::{div,mul_high}`, `zig::big_int` (`set`, `mul`, `to_int`, `big::{div,guess,take_off}`), `rux::zmath_fma` (`add_hi`, `add_lo`, `pl_hi`, `pl_lo`, `sub_lo`, `shr_lo`) |
| Đọc số | `zig::number::{parse,push_u64}` |
| Tính rồi mới kiểm tràn | `zig::math::{add_ok,sub_ok,mul_ok}` |
| Băm và phép thử riêng của test | các file `sz_*`, `x64_*`, `div_const.rux` |

`zig::math::add_ok` và hai hàm cùng loại tính trước rồi mới kiểm, nên ở O2 phải viết bằng `wrapping_*`.

### Giá

Máy 4 vCPU x86_64, mỗi cột là trung vị của 41 lần chạy ghim vào một lõi. Để đo được chương trình có chỗ quấn vòng, bản đo dùng `jo` nhảy tới lệnh kế tiếp thay vì trap (chỉ dựng tạm, không nằm trong repo).

| Chương trình | Tắt | Bật | Chênh |
|---|---:|---:|---:|
| `sha256` | 283 ms | 303 ms | +7% |
| `scan` | 65 ms | 66 ms | +2% |
| `hasher` | 61 ms | 74 ms | +21% |
| tự build (`rux`, `asm`, `vfy`, `x64`; 15 lần) | 2,06 s | 2,45 s | +19% |

Mã máy của bốn công cụ lớn thêm 5 đến 8%.

Ở `sha256` và `scan`, gần như toàn bộ giá là do lệnh `jo`. Ở `hasher` khoảng một nửa là do bộ tối ưu mất phép viết lại (69 ms khi tắt viết lại mà không có `jo`). O4 (bỏ kiểm ở chỗ đã chứng minh) lấy lại được cả hai phần.
