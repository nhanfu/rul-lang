# Lệnh thừa của `x64` trên `sha256`, `scan`, `hasher`

Ngày 02/01/2027, nhánh `claude/mp-r1-perf`, tách từ `claude/master-plan-next` tại `74cb3be6`. Bước 1 của phần tối ưu: chỉ đo, không đổi trình biên dịch. Bổ sung cho `perf-asm.md` (nhánh `claude/mp-r2-asm`), nơi so Rux với `ftlc` và với assembly viết tay.

## 1. Cách đo

Bản đã chứng minh (`ruxc`, không `--dev`, nên không còn kiểm tra biên trong các vòng dưới đây), đếm lệnh máy theo từng địa chỉ bằng callgrind, rồi đọc mã dịch ngược của các vòng nóng.

```sh
sh rux/bootstrap.sh
rux/build/ruxc --lib=$PWD/stdlib --lib=$PWD/rux examples/ftlc/sha256/sha256.rux /tmp/sha256
valgrind --tool=callgrind --dump-instr=yes --callgrind-out-file=/tmp/sha256.cg /tmp/sha256
objdump -D -b binary -mi386:x86-64 -Mintel --adjust-vma=0x400000 /tmp/sha256   # file không có bảng section
```

"Thừa" nghĩa là bỏ được mà kết quả không đổi, do tôi đọc từng lệnh và phân loại bằng tay. Đây là số **lệnh**, không phải thời gian: chưa có thay đổi nào để đo. `perf-asm.md` cho thấy `sha256` chạy nhiều lệnh hơn `ftlc` 49% nhưng chỉ chậm hơn 6%, vì thời gian nằm ở chuỗi phụ thuộc.

## 2. Tổng

| Chương trình | Lệnh đã chạy | Thừa, chỉ cần lệnh x86-64 thường | Thêm được nếu dùng lệnh mới hơn |
|---|---:|---:|---:|
| `sha256` | 5746 triệu | khoảng 805 triệu (14%) | `rorx`, `andn` (BMI): 738 triệu (13%) |
| `scan` | 456 triệu | khoảng 76 triệu (17%) | dạng AVX ba toán hạng: 24 triệu (5%) |
| `hasher` | 496 triệu | khoảng 134 triệu (27%) | - |

## 3. Từng vòng

### 3.1 `sha256` (hàm `block` chiếm 94%)

| Vòng | Lệnh mỗi lượt | Số lượt | Phần của cả chương trình | Thừa (thường) | Thừa (BMI) |
|---|---:|---:|---:|---:|---:|
| 64 lượt nén | 56 | 67,1 triệu | 65% | 8 | 8 |
| lịch `w[16..63]` | 30 | 50,3 triệu | 26% | 4 | 4 |
| sinh dữ liệu vào | 17 | 16,8 triệu | 5% | 4 | - |

Vòng nén, 8 lệnh thừa:

- `mov rdi,rsi` khi tính `S0`: một bản chép thêm.
- `mov rdi,r11`: giữ bản thứ hai của `c` trong `rdi` chỉ để dùng sau vòng.
- `lea rbx,[r9+r12]` rồi `mov r9d,ebx` (hai chỗ): một `lea` 32 bit là đủ.
- `mov rbx,[k]` rồi `add rsi,rbx`, tương tự với `w`: `add` đọc thẳng bộ nhớ được.
- `mov r12d,esi` và `mov esi,ebx` (phép `& MASK32`): làm phép cộng cuối ở 32 bit là mất.

BMI: `rorx` bỏ 6 lệnh `mov` trước `ror`; `andn` thay ba lệnh `mov ebx,0xffffffff`, `xor`, `and` của `(e ^ MASK32) & g`.

Ngoài số lệnh: ba trong tám từ trạng thái (`b`, `d`, `h`) nằm trên stack, 8 lần đọc, ghi bộ nhớ mỗi lượt, trong khi `rax`, `rcx`, `rdx` không dùng đến trong vòng này (`x6/ora` chỉ cấp 10 thanh ghi). Vòng dời `v[j] = v[j-1]` đã thành 8 lệnh chép mỗi lượt; đổi tên thanh ghi bằng cách trải vòng 8 lượt thì bỏ được phần lớn.

Vòng lịch: `mov r9,rsi`, `mov rdi,rsi` (chép thêm), `mov rsi,[w-16]` rồi `add` (gộp được), `mov ebx,ebx` (gộp vào phép cộng); BMI bỏ 4 lệnh `mov` trước `ror`.

Vòng sinh dữ liệu: `seed = next(seed)` đi qua một thanh ghi tạm (2 lệnh `mov`), và `mov rbx,r8; and rbx,0xff` trước một lệnh ghi byte (ghi thẳng `r8b`).

Không đáng kể: phần mở và kết của `block` (chép `v = h` qua một ô stack; mỗi lượt vòng đã trải còn một `mov r10d,N` không ai đọc), dưới 0,5%.

### 3.2 `scan`

| Đoạn | Lệnh | Số lần | Phần của cả chương trình | Thừa |
|---|---:|---:|---:|---:|
| sinh dữ liệu vào | 37 mỗi byte | 4,19 triệu | 34% | 6 mỗi byte |
| `find_byte3`: phần mở và kết | 26 mỗi lần gọi | 3,26 triệu | khoảng 19% | 13 mỗi lần gọi |
| `find_byte3`: vòng 16 byte | 15 mỗi lượt | 12,1 triệu | khoảng 37% | 1 (và 2 nếu dùng AVX) |
| `count_byte`: vòng 32 byte | 9 mỗi lượt | 5,24 triệu | 10% | không thấy |

- `find_byte3` được gọi trung bình mỗi 51 byte. Mỗi lần gọi nạp lại ba byte cần tìm vào ba thanh ghi `xmm` (`movd`, `punpck` hai lần, `pshufd` ba lần), nạp lại hằng và địa chỉ cuối: 11 lệnh không đổi trong suốt vòng `while at < N`, đưa ra trước vòng được. Thêm `mov rsi,rax` và `mov rbx,r8` trước `imul` ở phần kết.
- Vòng 16 byte: `lea rdx,[rax+0x10]` rồi `cmp` mỗi lượt; tính sẵn giới hạn thì bỏ được `lea`. Hai lệnh `movdqa` là vì SSE2 ghi đè toán hạng.
- Vòng sinh dữ liệu: 2 `mov` quanh `next`, `mov r8,rbx` thừa, `cmov` đi vòng qua `r8` rồi mới sang `rbx` (2), và `and rbx,0xff` trên một giá trị đã nhỏ hơn 256.

### 3.3 `hasher`

Mỗi lần băm (2,57 triệu lần) chạy khoảng 186 lệnh.

| Đoạn | Lệnh | Thừa | Ghi chú |
|---|---:|---:|---|
| trộn cuối (`finish`) | 72 | 18 | 14 là do nhân hai lần, xem dưới |
| chép phần dư vào `buf` | 26 | 14 | `push`, `pop` `rsi`, `rdi`; kiểm số byte âm; dựng địa chỉ qua 10 lệnh thay vì 3 |
| điền 0 phần còn lại | 26 | 8 | dựng địa chỉ vòng vèo; giá trị 0 được nhân ra 8 byte lúc chạy (`movzx`, `movabs`, `imul`) |
| đầu vòng và `st` | 33 | 8 | 4 lệnh `mov` nối đuôi, 4 lệnh ghi `st` bị ghi đè ngay |
| khối 16 byte (mỗi khối) | 22 | 4 | |

Nhân hai lần: `mum(x, y)` là `(x * y) ^ mul_high_u(x, y)`, và `x64` sinh `imul` cho nửa thấp rồi `mul` cho nửa cao. Một lệnh `mul` đã cho cả hai (`rdx:rax`).

```
mov  rdi,r12          ; cần:  mov rax,r12
imul rdi,rbx          ;       mul rbx
mov  rax,r12          ;       xor rax,rdx
mul  rbx
mov  rbx,rdx
mov  r12,rdi
xor  r12,rbx
```

Khối 16 byte còn một `lea rbx,[r13+8]` trước lệnh đọc (gộp vào địa chỉ được). `load_le64(buf, 0)` và `load_le64(buf, 8)` nạp chỉ số hằng vào `ebx` rồi mới đọc.

Chưa tính là thừa: phép `% 48` có dấu (8 lệnh, cần biết giá trị không âm mới rút được).

## 4. Nên làm gì trước

| Thứ tự | Việc trong `x64` | Được ở đâu | Ghi chú |
|---|---|---|---|
| 1 | bớt `mov` nối đuôi, gộp tải vào phép tính, gộp mặt nạ 32 bit | cả ba | rộng nhất, không đổi tập lệnh |
| 2 | một `mul` cho `x * y` và `mul_high_u(x, y)` | `hasher`, khoảng 8% | một mẫu cục bộ |
| 3 | dựng `bulk copy`, `bulk fill` ngắn gọn; điền 0 bằng `xor eax,eax` | `hasher`, khoảng 11% | `push`, `pop` cần `ora` biết thanh ghi bị dùng |
| 4 | đưa phần không đổi của `find_byte3` ra trước vòng ngoài | `scan`, khoảng 8% | |
| 5 | cho `ora` dùng `rax`, `rcx`, `rdx` khi vòng không cần chúng | `sha256` | bớt truy cập stack hơn là bớt lệnh |
| 6 | `rorx`, `andn`, dạng AVX | `sha256` 13%, `scan` 5% | đổi yêu cầu CPU tối thiểu, cần quyết định |

## 5. Giới hạn

- Chỉ ba chương trình; chương trình khác có thể lệch hẳn.
- Số "thừa" là ước lượng đọc tay, sai vài lệnh mỗi vòng là bình thường; chưa viết thử bộ sinh mã nào để kiểm.
- Chưa đo thời gian. Muốn biết được bao nhiêu mili giây thì phải làm từng việc rồi chạy lại `examples/ftlc/run.py`.
