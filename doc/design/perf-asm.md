# Rux, assembly viết tay và ftlc: `sha256`, `scan`, `hasher`

Ngày 02/01/2027, nhánh `claude/mp-r2-asm`. Ba module của `examples/ftlc/` được viết lại bằng assembly x86-64 (`<module>/asm/<module>.S`) để biết Rux và `ftlc` còn cách giới hạn của máy bao xa, và vì đâu.

## 1. Cách đo

- Máy: container Linux x86_64, 4 vCPU Xeon 2,3 GHz (AVX2, BMI2, SHA extensions, AVX-512 không dùng), máy ảo, không có bộ đếm phần cứng nên không đo được số chu kỳ.
- `ftlc` 0.5.9 (nhánh `rux-port` của `nhanfu/ftlc`, `8bd1686`), dựng bằng `g++-14` rồi tự dựng lại một lần (`build/stage1` theo `docs/build.md`). Không phải bản phát hành.
- `g++-14` 14.2. Rux: `claude/master-plan-next` tại `aa6f4121`, bản đã chứng minh (`ruxc`, không `--dev`).

```sh
sh rux/bootstrap.sh
python3 examples/ftlc/run.py FTLC_CHECKOUT --ftlc=PATH_TO_FTLC --only=sha256,scan,hasher --reps=25
```

Cả chương trình, trung vị 25 lần, mọi cột in cùng một giá trị:

| Module | g++ -O2 | g++ -O3 | ftlc | Rux | asm | asm plain |
|---|---:|---:|---:|---:|---:|---:|
| sha256 | 554 ms | 250 ms | 273 ms | 284 ms | 81 ms | 187 ms |
| scan | 66 ms | 66 ms | 56 ms | 64 ms | 43 ms | 58 ms |
| hasher | 63 ms | 63 ms | 55 ms | 60 ms | 31 ms | - |

- **asm:** mọi lệnh máy này có. `sha256` dùng SHA extensions khi CPU có, `scan` dùng AVX2.
- **asm plain:** đúng tập lệnh và thuật toán của bản C++: `sha256` chỉ AVX2 và BMI2 (`ftlc` cũng sinh `rorx`, `ymm`), `scan` SSE2 với một lần tìm cho mỗi byte khớp, như `scan.h`. `hasher` không có bản này.

Phần tạo dữ liệu đầu vào giống nhau ở mọi cột. Trừ nó đi (chạy bản không có vòng đo, lấy nhỏ nhất của 40 lần; số lệnh máy đếm bằng callgrind):

| Module | ftlc | g++ -O3 | Rux | asm plain | asm |
|---|---:|---:|---:|---:|---:|
| sha256, thời gian | 235 ms | 212 ms | 250 ms | 150 ms | 50 ms |
| sha256, lệnh máy | 3,67 tỉ | 4,17 tỉ | 5,46 tỉ | 1,99 tỉ | không đếm được |
| scan, thời gian | 44 ms | 51 ms | 52 ms | 47 ms | 32 ms |
| scan, lệnh máy | 243 triệu | 298 triệu | 301 triệu | 280 triệu | 102 triệu |
| hasher, thời gian | 52 ms | 60 ms | 57 ms | - | 27 ms |
| hasher, lệnh máy | 361 triệu | 311 triệu | 478 triệu | - | 204 triệu |

## 2. Chênh lệch đến từ đâu

Mỗi kết luận dưới đây được thử bằng một bản assembly đổi đúng một thứ (bản nháp, không nằm trong repo). Số là cả chương trình, nhỏ nhất của 40 lần.

| Thử | Kết quả | So với |
|---|---:|---|
| `sha256` plain nhưng tính lịch `w` từng từ một như C++ | 282 ms | plain 187 ms, `ftlc` 265 ms |
| `hasher` chép khối cuối từng byte vào bộ đệm | 54 ms | asm 29 ms, `ftlc` 54 ms |
| `scan` SSE2 nhưng lấy mọi byte khớp từ một mặt nạ 64 byte | 44 ms | asm 42 ms, plain 57 ms |

### 2.1 `sha256`: trình biên dịch không vector hóa lịch thông điệp

- Vòng 64 lượt là một chuỗi phụ thuộc: lượt sau cần `a` và `e` của lượt trước. Viết tay không rút ngắn được chuỗi này bằng lệnh thường. `ftlc` đã giữ `v[8]` trong thanh ghi, tốn thêm bảy lệnh chép mỗi lượt để xoay chúng, còn bản viết tay xoay tên thanh ghi.
- Phần `ftlc` thua là 48 từ `w[16..63]`: tính từng từ một. Bản viết tay tính bốn từ một lượt, hai khối một lúc trong hai nửa `ymm`. Bỏ chỗ này thì bản viết tay chậm bằng `ftlc`.
- SHA extensions (`sha256rnds2`, `sha256msg1`, `sha256msg2`) làm phần lõi còn 50 ms, nhanh hơn `ftlc` 4,7 lần. Không trình biên dịch nào ở bảng tự sinh được các lệnh này từ C++ thường.

Rux chạy nhiều lệnh hơn `ftlc` 49% nhưng chỉ chậm hơn 6%, vì thời gian nằm ở chuỗi phụ thuộc. Lệnh thừa thấy được trong vòng lặp: `rotr32` thành `mov` rồi `ror` (không dùng `rorx`), `~e & g` thành `mov`, `xor`, `and` (không dùng `andn`), và ba trong tám từ trạng thái nằm trên stack.

### 2.2 `scan`: thuật toán, không phải độ rộng vector

- `scan.h` và bản Rux gọi một lần tìm cho mỗi byte khớp, trung bình cách nhau khoảng 51 byte. Mỗi lần gọi đọc lại những byte đã so.
- Bản viết tay so 64 byte một lần, được một mặt nạ 64 bit, rồi lấy từng bit ra bằng `tzcnt`, `blsr`. Đây là toàn bộ phần thắng: cùng cách đó bằng SSE2 được 44 ms, AVX2 chỉ thêm 2 ms.
- Giữ nguyên thuật toán (plain, 47 ms) thì `ftlc` (44 ms) đã ngang mức viết tay, Rux (52 ms) chậm hơn khoảng 20%.

### 2.3 `hasher`: khối cuối

- Lõi là phép nhân 64 x 64 ra 128 bit. Không có lệnh vector cho phép này, nên bản viết tay cũng tính vô hướng và chỉ giữ trạng thái trong thanh ghi.
- Chuỗi dài 1 đến 48 byte, nên gần như lần băm nào cũng có khối cuối thiếu. C++ chép nó vào `buf_`, rồi chép lần nữa vào `last`, rồi đọc lại hai từ 8 byte. Bản viết tay đọc thẳng 16 byte và che phần thừa bằng một mặt nạ (`movdqu`, `pand`).
- Chỉ riêng chỗ này đã là cả khoảng cách với `ftlc`: đổi nó về chép từng byte thì bản viết tay chậm bằng `ftlc`.

Rux làm được việc này ngay với ngôn ngữ hiện có, không cần vector: cho arena `txt` dài thêm 16 byte, đọc khối cuối bằng `load_le64` rồi `&` với mặt nạ, bỏ hai vòng chép và điền vào `buf`. Bản nháp qua được phần chứng minh, in đúng giá trị, và chạy **41 ms** thay cho 57 ms (`ftlc` 54 ms). Bản port trong repo chưa đổi, vì nó đang là bản dịch sát của C++.

## 3. Rux thiếu gì

| Để đạt | Cần thêm | Được |
|---|---|---|
| `scan` như asm | builtin trả mặt nạ các byte khớp trong 64 byte, và `ctz`. Rux chưa có cả hai | khoảng 44 thành 32 ms ở phần lõi (đo trên asm) |
| `sha256` như asm plain | kiểu vector 32 bit, hoặc builtin tính bốn từ lịch một lượt | 250 thành khoảng 150 ms ở phần lõi |
| `sha256` như asm | builtin một khối SHA-256 hạ xuống SHA extensions, có đường thường khi CPU không có | khoảng 50 ms ở phần lõi |
| lệnh thừa của `sha256` | `x64` dùng `rorx`, `andn` khi có BMI | ít lệnh hơn; thời gian chắc ít đổi (xem 2.1) |

Hai cột "được" đầu là số đo của bản assembly, không phải dự đoán chắc chắn cho Rux.

## 4. Giới hạn

- Assembly chỉ cho x86-64 Linux, cần AVX2 và BMI2. Chỉ dò SHA extensions lúc chạy.
- Assembly không kiểm tra biên và không được chứng minh. Nó là mốc đo, không phải mã để dùng.
- Một máy ảo dùng chung: số dao động cỡ 10%, chỉ nên đọc tỉ lệ. Trên CPU khác, nhất là CPU khác hãng, tỉ lệ có thể khác.
