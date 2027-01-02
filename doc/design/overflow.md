# Tràn số nguyên

Ngày 02/01/2027, nhánh `claude/mp-r2-audit`. Tài liệu này ghi hiện trạng, quyết định D-N53, D-N54 và kết quả các bước. Đã xong O1 (`x64 --overflow-trap`, mặc định tắt), O3 (biểu thức hằng tràn là lỗi biên dịch), O4 (bỏ kiểm ở chỗ không thể tràn) và một phần O2 (`wrapping_*` không bị trap, trap 79 có thông báo).

## Hiện trạng

Đã chạy trên x86-64, build `ruxc` có chứng minh.

| Phép | Bây giờ |
|---|---|
| `+ - *`, `-x`, `+=`, `-=`, `*=` trên `i64` | quấn vòng, không báo. `9223372036854775807 + 1` ra số âm |
| biểu thức hằng `9223372036854775807 + 1` | không build: `arithmetic may overflow i64` (O3) |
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

Chỗ nào không thể tràn thì bỏ kiểm (O4). Bộ sinh mã tự tính cận của toán hạng; nó chưa được nghe front end đã chứng minh những gì.

Một lợi ích có thể có: sau một phép có kiểm tràn mà chương trình còn chạy, kết quả đúng bằng giá trị toán học, nên điều kiện ±2^24 của D-M14 có thể bỏ được cho `+`, `-` và nhân với hằng. Khi đó bớt phải viết `requires`. Cần rà soát kernel trước, chưa làm.

## Các bước

| Bước | Việc | Xong khi |
|---|---|---|
| O1 | Cờ `--overflow-trap` cho x64 (`rux/x6/ovf.rux`), chạy test với cờ, liệt kê chỗ cố ý quấn vòng, đo giá | XONG, kết quả ở dưới |
| O2 | Đánh dấu phép `wrapping_*` (D-N54) và đổi các chỗ cố ý quấn vòng: XONG, thông báo cho trap 79: XONG. Còn lại: bật mặc định trên x64, sau đó `aarch64`, wasm, asm. Cột `i64` theo cùng luật | toàn bộ test và gate qua khi bật; mỗi backend có test trap 79 |
| O3 | Lỗi biên dịch cho biểu thức hằng bị tràn | XONG |
| O4 | Bỏ kiểm ở chỗ không thể tràn (`rux/x6/orange.rux`) | XONG, kết quả ở dưới |
| O5 | Nới D-M14 | rà soát kernel xong |

## Kết quả O1

### Cách dùng và phạm vi

`x64 --overflow-trap`: `+ - *` trên `i64` bị tràn thì thoát với mã 79 và in `trap 79: the result of an i64 + - * does not fit` (thư viện `--shared` không in dòng này). `wrapping_*` và `u64` không bị kiểm (D-N54, dưới đây). Cờ áp dụng cho cả bộ sinh mã thường và bộ tối ưu. Ở bộ tối ưu, phép được kiểm không còn đổi thành `lea` hoặc `shl`, không được kéo ra khỏi vòng lặp hay chạy trước nhánh, và vòng lặp chứa nó không gộp thành lệnh khối.

Khi kèm `--map`, trước trap có một điểm dừng (`int3`) để tìm dòng bằng gdb.

Chưa kiểm: phép trên cột và trong kernel, các backend khác, `--shared` và `--sched`.

Bộ tối ưu vẫn được bỏ một phép tính không ảnh hưởng tới giá trị nào, ví dụ `(y * z) * 0`. Khi đó chương trình không trap nhưng cũng không giữ giá trị sai. So 2500 chương trình ngẫu nhiên với một bản tham chiếu: không có kết quả sai, 701 trap đúng chỗ, 13 trường hợp không trap thuộc loại này (chạy riêng, không nằm trong repo).

### Test ở O1

Trước khi đổi sang `wrapping_*`: với cờ, `rul test rux/tests/rux` cho 1185 qua, 190 lỗi ở 156 file, cả 156 file đều dừng ở trap 79. Không cờ: 1375 qua.

### Chỗ cố ý quấn vòng

Danh sách tìm được ở O1. Các chỗ này, cùng vài chỗ tìm thêm sau đó, nay đã viết bằng `wrapping_*`.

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

Tìm thêm khi đổi: `rx/base.rux` (đọc số nguyên), `rl_reader.rux`, `tools/link/lk` và `opt/o/out.rux` (băm), `rux/zmath_fma.rux` (`(1 << k) - 1` với `k = 63`).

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

## D-N54: `wrapping_*` được đánh dấu trên node

Front end hạ `wrapping_add`, `wrapping_sub`, `wrapping_mul` thành lệnh `Add`, `Sub`, `Mul` như phép thường, nên phải có dấu phân biệt. Dấu là `pol=wrap` (chính sách lịch số 8) trên node, không thêm opcode. `asm` nhận tên `wrap`, `vfy` và bộ đọc `.rl` cho phép giá trị 8, x64 đọc nó. Các backend khác không đọc byte này.

- Phép `+ - *` trên `u64`, kể cả các phép bên trong chia `u64`, cũng được đánh dấu: chúng đã được chứng minh không tràn `u64` nhưng có thể vượt 2^63.
- Với cờ bật, phép có kiểm chỉ dùng chung giá trị với phép có kiểm khác. Nếu không, `a + 5` có kiểm đứng sau `wrapping_add(a, 5)` sẽ lấy lại kết quả đã quấn và mất kiểm. Phép quấn vòng được tối ưu như mọi phép không kiểm (từ O4). `rux/check_overflow.sh` giữ trường hợp này.
- `asm` trong `rux/seed` không biết tên `wrap`, nên `bootstrap.sh` bỏ dấu ở stage 1. `--quick` với công cụ cũ trong `rux/build` sẽ lỗi một lần; chạy bootstrap đầy đủ là hết.

Cách viết khác đã cân nhắc: opcode mới (phải sửa mọi backend) và byte `proof` (đã có nghĩa ở lệnh khác).

## O3: biểu thức hằng

Số nguyên và tên hằng nối bằng `+ - *` và dấu trừ một ngôi. Nếu kết quả không vừa `i64` thì không build, trong cả khai báo `const` lẫn trong thân hàm. Phép dịch bit không tính. Một số viết thẳng quá lớn, như `9223372036854775808`, vẫn quấn vòng như trước.

## Kết quả sau khi đổi

- Không cờ và có cờ: `rul test rux/tests/rux` cho 1386 qua, 0 lỗi.
- 2984 chương trình ngẫu nhiên trộn phép thường với `wrapping_*`, build có cờ, không có giá trị sai. Lượt đầu tìm ra một lỗi: `x6/oguard` ghép loại phép tính lên trên byte cờ khi tìm giá trị dùng lại, nên bit của phép quấn vòng phải nhỏ hơn 256; đã sửa và `rux/check_overflow.sh` giữ trường hợp này.
- Compiler được build với cờ (`rux`, `asm`, `vfy`, `x64`, `oblig`, `link`) chạy hết bộ test và tự dịch lại ra đúng từng byte, không trap. Đây chỉ là những đường mà đầu vào đó đi tới.
- IR của các file test đã đổi giống hệt trước, trừ dấu `pol=wrap`.

## Kết quả O4

### Cách làm

`rux/x6/orange.rux` chạy sau `x6/oopt`, trước mọi bước dời lệnh, và chỉ khi có `--overflow-trap`. Nó đi một lượt qua từng hàm và giữ khoảng `[nhỏ nhất, lớn nhất]` cho mỗi biến. Nếu mọi giá trị trong khoảng của hai toán hạng đều cho kết quả vừa `i64` thì bỏ kiểm. Khoảng đến từ:

- hằng, `&`, `>>`, `<<`, `/` và `%` cho hằng, byte, độ dài arena cố định;
- nhánh không được đi (`while i < n` cho biết trong thân `i < n`);
- chỉ số đã qua kiểm biên;
- bộ đếm trong vòng lặp chỉ tăng (`i = i + c`) hoặc chỉ giảm.

Giá trị đọc từ arena `i64`, tham số và kết quả gọi hàm không có khoảng, nên phép dùng chúng vẫn được kiểm. `invariant`, `requires` và chứng minh của front end chưa được dùng.

### Quyết định

- Phân tích nằm trong bộ sinh mã, không thêm đường truyền từ front end. Ít chỗ phải sửa hơn và không phải đổi định dạng `.rl`; đổi lại bỏ được ít kiểm hơn.
- Phép có kiểm có số giá trị riêng trong `x6/olocal`. Phép đã bỏ kiểm có thể bị kéo ra trước nhánh, ở đó nó có thể quấn; phép có kiểm không được lấy kết quả đó.
- Bỏ bit đánh dấu phép quấn vòng (`F_WRAP`): số giá trị riêng ở trên đã đủ, và phép quấn vòng lấy lại các phép viết lại.

### Lỗi fuzz tìm ra khi làm, đã sửa

- Hai số giá trị cho cùng một `p + 1` khiến `x6/olocal` coi là hai phần tử khác nhau, nên đọc lại giá trị cũ sau khi ghi.
- Phép có kiểm được gộp xuyên qua một phép quấn vòng (`wrapping_add(x, 5) + 10` thành `x + 15` có kiểm), nên trap oan.

`rux/check_overflow.sh` giữ cả hai, cùng hai trường hợp phải còn kiểm (bộ đếm sát `i64` lớn nhất, nhánh chừa chỗ cho `+ 1` mà không đủ cho `+ 2`).

### Test

- `rul test rux/tests/rux`: 1392 qua, 0 lỗi, cả khi có cờ và không cờ.
- Khoảng 5800 chương trình ngẫu nhiên (vòng lặp sát biên `i64`, nhánh, phép bit, chỉ số), so với một mô hình bằng Python: bản cuối không có giá trị sai. Một số trường hợp không trap vì kết quả không được dùng (như ở O1). Bộ fuzz không nằm trong repo.
- Không cờ, mã máy sinh ra cho ba bài đo giống từng byte so với trước.

### Giá

Cùng máy và cách đo như O1. `sha256`, `scan`, `hasher` build bằng `ruxc`; "trước" là compiler ở commit trước O4.

| Chương trình | Tắt | Bật, trước | Bật, O4 |
|---|---:|---:|---:|
| `sha256` | 285 ms | 305 ms (+7%) | 293 ms (+3%) |
| `scan` | 66 ms | 67 ms (+2%) | 66 ms (0%) |
| `hasher` | 62 ms | 75 ms (+22%) | 73 ms (+18%) |
| tự build (15 lần) | 2,09 s | 2,30 s (+10%) | 2,20 s (+6%) |

Số lệnh `jo`: `sha256` từ 122 còn 106, `scan` 24 còn 19, `hasher` 69 còn 54, bốn công cụ giảm 11 đến 22%. Bản thân phân tích làm `x64` chạy lâu thêm khoảng 2% khi bật cờ.

Giá còn lại ở `hasher` là các phép nhân cố ý tràn mà bài này chưa viết bằng `wrapping_*`. Thử viết lại `hasher` và `scan` như vậy (bản thử không nằm trong repo), trap thật: `hasher` +6% (trước O4 là +13%), `scan` không chênh (trước +3%).

## Còn lại

- Bật mặc định (phần còn lại của O2), sau khi phần tối ưu compiler xong (D-N55). Trước đó `examples/ftlc/hasher` và `scan` phải viết chỗ cố ý tràn bằng `wrapping_*`.
- Cho bộ sinh mã nghe chứng minh của front end (`requires`, `invariant`, kiểu). Khi đó bỏ được thêm kiểm.
- `x64 --map=PATH` mà theo sau còn cờ khác thì đường dẫn bản đồ bị ghi đè (lỗi có từ trước, trong `x6/dyn.rux`).
