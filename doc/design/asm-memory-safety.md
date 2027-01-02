# Rux: an toàn bộ nhớ cho assembly x64 (bản nháp 1, 02/01/2027)

**Bước AS1 và AS2 đã có trong trình kiểm tra riêng (mục 11); phần còn lại là đề xuất.** Hôm nay chương trình Rux chưa nhận khối `asm { }` hay `asm fn`. Assembly chỉ vào được qua `extern` (thư viện ngoài): Rux chứng minh khoảng buffer đưa vào, còn bên trong hàm thì tin hoàn toàn.

Mục tiêu: hàm assembly được nhận thì mọi lần đọc, ghi của nó nằm trong vùng được đưa cho nó hoặc trong stack của chính nó, và nó trả quyền chạy về đúng chỗ. Lệnh nào không có trong danh sách cho phép thì bị từ chối.

**Khả thi không:** khả thi với hàm không gọi hàm khác, không nhảy gián tiếp, vùng nhớ khai trước. Thử trên `sha256_compress` (mục 9): 107 lệnh cần thêm 7 dòng khai báo. Mình kiểm bằng tay; trình kiểm tra ở mục 11 chưa được thử trên hàm này (việc của bước AS3).

## 1. Khai báo

Đề xuất: viết asm ngay trong file Rux, cùng `requires` như hàm thường. Mỗi tham số gắn với một thanh ghi theo System V.

```
asm fn sum(r: arena u64, n: i64) -> i64
  requires 0 <= n && n <= len(r)
  clobbers(rcx)
{
    xor eax, eax            ; r ở rdi, n ở rsi
    xor ecx, ecx
.loop:
    invariant 0 <= rcx && rcx <= n
    cmp rcx, rsi
    jae .done
    add rax, [rdi + rcx*8]  ; phải chứng minh 8*rcx + 8 <= 8*len(r)
    inc rcx
    jmp .loop
.done:
    ret
}
```

## 2. Trình kiểm tra theo dõi gì

Tại mỗi lệnh, mỗi thanh ghi là một trong ba loại:

- **Con trỏ:** vùng nào, cách đầu vùng bao nhiêu byte. Chỉ được cộng, trừ số nguyên.
- **Số:** biểu thức theo tham số, ví dụ `rcx < n`.
- **Không biết:** không được dùng làm địa chỉ.

Giá trị đọc từ vùng luôn là "không biết" (chỉ là số). Ghi phần 8 hay 16 bit của thanh ghi làm nó thành "không biết". Cờ chỉ cho sự kiện khi lệnh nhảy đứng sau `cmp`, `test`, `add`, `sub`, và phân biệt so có dấu (`jl`) với không dấu (`jb`).

## 3. Luật theo loại lệnh

| # | Lệnh | Phải chứng minh |
|---|---|---|
| A1 | đọc `[base + index*scale + disp]`, `k` byte | `base` là con trỏ vào vùng R; cả `k` byte nằm trong R |
| A2 | ghi | như A1, và R được khai là có ghi |
| A3 | đọc rồi ghi (`add [m], x`, `xchg`, `lock`) | cả A1 và A2 |
| A4 | `lea` | không truy cập; chỉ tính loại mới của thanh ghi |
| A5 | `rep movs`, `rep stos` | cả khoảng `rcx` phần tử nằm trong vùng; không cho `std` |
| A6 | vector `movdqu`, `vmovdqu` (16, 32 byte) | như A1, A2 với `k` = 16 hoặc 32 |
| A7 | lệnh đòi căn 16 byte (`movdqa`, toán hạng bộ nhớ của SSE cũ) | thêm: địa chỉ chia hết cho 16 |
| A8 | SHA (`sha256rnds2`, `sha256msg1`, `sha256msg2`), AES | trên thanh ghi; toán hạng bộ nhớ theo A1, A7; CPU phải có lệnh (kiểm trước khi gọi) |
| A9 | `push`, `pop`, `[rsp + d]` | chỉ trong khung stack đã khai; không dùng vùng dưới `rsp` |
| A10 | `ret` | `rsp` về như lúc vào; `rbx`, `rbp`, `r12` đến `r15` được trả lại |
| A11 | `jmp`, `jcc` | chỉ tới nhãn trong cùng hàm; không nhảy gián tiếp |
| A12 | `call` | bản đầu: cấm. Sau: chỉ gọi hàm có hợp đồng, chứng minh `requires`, quên thanh ghi và độ dài có thể đổi |
| A13 | `vpgather*`, `syscall`, `int`, lệnh đặc quyền, `fs:`/`gs:` | cấm trong bản đầu |
| A14 | `lea reg, [rel bảng]` (bảng hằng) | `reg` là con trỏ vào bảng chỉ đọc, độ dài đã biết |
| A15 | cất một con trỏ vào stack | khai ô cất; chỉ lệnh cất được ghi vào ô đó |

## 4. Vòng lặp

Mỗi nhãn được nhảy ngược tới phải có `invariant`: loại của các thanh ghi và điều kiện giữa chúng. Trình kiểm tra chứng minh nó đúng lúc vào và vẫn đúng sau mỗi vòng. Vòng lặp chạy con trỏ tới cuối viết được là `r <= rdi && rdi <= rsi`. Vòng lặp có dừng hay không thuộc phần không crash.

## 5. Phần phải tin

- **Bảng lệnh:** mỗi lệnh đọc gì, ghi gì, bao nhiêu byte, đổi thanh ghi và cờ nào. Sai một dòng là một lỗ.
- Bộ đọc và bộ mã hóa assembly, trình kiểm tra, nhân chứng minh.
- Nơi gọi trong Rux đưa đúng địa chỉ đầu và độ dài.
- CPU và hệ điều hành.

Bản này không nói gì về kết quả đúng hay sai, treo, chia cho 0, lệnh CPU không có, hay thời gian chạy cố định cho mã mật.

## 6. Hiện trạng

| Cần | Hôm nay |
|---|---|
| asm trong chương trình Rux | chưa có; trình biên dịch từ chối `asm { }` |
| gọi asm qua `extern` | có; chỉ kiểm khoảng buffer ở nơi gọi |
| chứng minh chỉ số, `requires`, `invariant`, nhân | có cho Rux; chưa thử dùng cho asm |
| bộ đọc assembly x64, theo dõi thanh ghi, stack | có cho lệnh số nguyên, stack và `rep` (mục 11) |
| số lớn hơn 2^24 | nhân chứng minh chỉ nhận số trong ±2^24, mà một vùng dài tới 2^28 byte; phải tính theo phần tử hoặc mở rộng nhân |

## 7. Áp vào assembly có sẵn

Với `assemblium`: phải viết thêm hợp đồng cho từng hàm. Khoảng 155 hàm dùng thanh ghi ngữ cảnh riêng (`rbx`, `r13`, `r15`) phải khai thêm đầu vào. Hàm có nhảy gián tiếp (ví dụ JIT) sẽ không qua bản đầu. Đây là ước lượng, chưa thử hàm nào.

## 8. Các bước làm

1. `asm fn`, lệnh số nguyên cơ bản, A1 đến A4, A10, A11, `invariant`; mỗi luật một chương trình phá luật phải bị từ chối.
2. Stack (A9), `rep` (A5).
3. Vector và SHA (A6 đến A8); thử trên `sha256` và `chacha20`.
4. Gọi hàm (A12).

## 9. Thử trên `sha256_compress`

Hàm của `assemblium` (giấy phép MIT), bản ở `examples/assemblium/asm/kernels.asm`, 107 lệnh, 16 loại lệnh. Không đổi lệnh nào. Phần phải viết thêm, 7 dòng:

```
asm fn sha256_compress(h: mut arena u32, block: arena u8)      ; h ở rdi, block ở rsi
  requires len(h) >= 8 && len(block) >= 64
  const k: arena u32 = sha256_k                                 ; 64 từ
  stack 264, spill [rsp + 256] = h
...
.load_w:    invariant 0 <= rcx && rcx <= 15
.expand_w:  invariant 16 <= rcx && rcx <= 63
.round:     invariant 0 <= rcx && rcx <= 63 && rbp == k
```

Kiểm bằng tay, khung stack 264 byte, `W[64]` ở 0 đến 255, con trỏ `h` cất ở 256 đến 263:

| Chỗ | Truy cập | Byte xa nhất | Giới hạn |
|---|---|---|---|
| `.load_w` đọc | `[rsi + rcx*4]` | 4·15 + 4 = 64 | `block` 64 byte |
| `.load_w` ghi | `[rsp + rcx*4]` | 64 | `W` 256 |
| `.expand_w` đọc | `[rsp + rcx*4 - 64]` đến `- 8` | thấp nhất 4·16 − 64 = 0, cao nhất 248 | `W` 0 đến 256 |
| `.expand_w` ghi | `[rsp + rcx*4]` | 4·63 + 4 = 256 | không chạm ô cất `h` ở 256 |
| `.round` đọc | `[rbp + rcx*4]`, `[rsp + rcx*4]` | 256 | bảng `k` 256 byte, `W` 256 |
| đọc và cộng vào `h` | `[rdi + 0]` đến `[rdi + 28]` | 32 | `h` ít nhất 32 byte, được ghi |
| `push`, `pop`, `sub`, `add rsp` | 6 thanh ghi, 264 byte | cân bằng | `rsp` và thanh ghi được trả lại |

Chỗ dễ sai nhất là vòng `.expand_w`: nếu chạy thêm một lượt (`rcx` = 64), lệnh ghi đè lên con trỏ `h` đã cất, và cuối hàm cộng kết quả vào một địa chỉ bậy. `invariant` cùng ô cất khai trước bắt được đúng lỗi này.

Nhận xét: đáng làm tiếp cho các hàm băm và mã hóa cùng kiểu (vòng lặp đếm, chỉ số theo bộ đếm). Hàm chạy con trỏ, quét theo dữ liệu (giải nén, đọc từng bit) sẽ cần `invariant` dài hơn; chưa thử.


## 10. Đối chiếu với đặc tả Rux (AS0)

Mỗi dòng của `memory-safety-spec.md`: trong `asm fn` luật đó thành gì. "AS1" là trình kiểm tra `rux/asmsafe.rux` giữ từ bước này; "AS2" đến "AS4" là bước sau (`master-plan.md`); "lỗ" là chưa có gì giữ. Chưa dòng nào áp cho file `.asm` gọi qua `extern`: phần đó vẫn tin hoàn toàn.

| # | Luật của Rux | Trong `asm fn` | Trạng thái |
|---|---|---|---|
| M1 | chỉ số ngoài vùng | mọi toán hạng bộ nhớ: cả khoảng byte nằm trong vùng (A1, A2, A3) | AS1 |
| M2 | đọc, ghi nhiều byte | như trên, `k` = 1, 2, 4, 8; 16 và 32 byte (A6) | AS1; vector: AS3 |
| M3 | khoảng đưa cho `sys_*`, `find_byte`, `extern` | không gọi được gì (`call`, `syscall` bị từ chối); `rep` (A5) | `rep`: AS2; `call`, `syscall` cấm; gọi: AS4 |
| M4 | `a[i] = f()` mà `f` làm `a` ngắn lại | không đổi được độ dài vùng; không gọi hàm | AS1 cấm; AS4 phải quên độ dài |
| M5 | hàm được gọi đổi độ dài | như M4 | AS4 |
| M6 | chỉ số bị tràn số | một giá trị chỉ được tin khi chứng minh được nó không vượt ±2^40; còn lại là không biết | AS1 |
| M7 | khối `data` ngoài biên | bảng `const` có độ dài khai trước (A14), chỉ đọc | AS1 |
| M8 | `gather` | giá trị đọc từ vùng là không biết, phải chặn trước khi làm chỉ số; `vpgather` bị từ chối | AS1 |
| M9 | chuỗi cho C thiếu byte 0 | không gọi được C | lỗ tới AS4 |
| M10 | `sha256_try` với vùng ngắn | toán hạng bộ nhớ của lệnh SHA theo A1, A7 | AS3 |
| M11 | cột và pipeline | `asm fn` không nhận cột | lỗ |
| L1 | dùng sau `drop`, `move`, `send` | asm không trả được vùng; nơi gọi phải đưa vùng còn giữ | lỗ: `asm fn` chưa gọi được từ Rux |
| L2 | `drop` hai lần | asm không `drop` | không xảy ra |
| L3 | ghi vùng đang cho mượn | nơi gọi quyết định | lỗ: như L1 |
| L4 | `new`, `grow` quá kích thước | asm không cấp vùng | không xảy ra |
| L5 | `new`, `grow` sau `move` | asm không cấp vùng | không xảy ra |
| L6 | đọc ô chưa ghi | trong vùng thì như Rux (chưa rà); ô stack chưa ghi đọc ra một số bất kỳ, không dùng làm địa chỉ được | stack: AS2 |
| L7 | dùng lại chỉ số của pool | lỗi logic, không ra ngoài vùng | như Rux: chưa |
| L8 | arena record, `opaque`, `own` | chỉ nhận arena `u8`, `u16`, `u32`, `u64`, `i64` | lỗ |
| C1 | hai task cùng ghi | `asm fn` không tạo task; vùng ghi phải khai `mut`, nơi gọi giữ độc quyền | lỗ: như L1 |
| C2 | coroutine sang thread khác | asm không làm được | không xảy ra |
| C3 | độ dài cũ sau khi tạm treo | không treo được (`syscall` bị từ chối) | AS1 cấm |
| C4 | hủy task, đóng hàng đợi | asm không làm được | không xảy ra |
| E1 | đưa cho C độ dài lớn hơn vùng | độ dài vào hàm qua tham số và `requires`; nơi gọi phải chứng minh `requires` | lỗ: như L1 |
| E2 | bản thân hàm C | thân `asm fn` được kiểm thay vì tin | AS1 |
| E3 | `--shared`: C đưa buffer vào | `asm fn` không export | không xảy ra |
| E4 | `--shared`: hàm export | như E3 | không xảy ra |
| F1 | gọi qua bảng ngoài bảng | không có nhảy, gọi gián tiếp (A11) | AS1 cấm |
| F2 | đệ quy tràn stack | không gọi hàm; khung stack tối đa 4096 byte (A9) | AS2 |
| T1 | ép kiểu mất giá trị | lệnh 32 bit cắt giá trị theo định nghĩa; trình kiểm tra chỉ giữ giá trị khi nó vừa 32 bit | AS1 |
| T2 | `f64` sang `i64` | không có lệnh số thực | không xảy ra |

Riêng của assembly, Rux không có: trả quyền chạy đúng chỗ và trả lại thanh ghi (A10, AS1), chỉ nhảy trong hàm (A11, AS1), con trỏ cất trên stack (A15, AS2).

## 11. Trình kiểm tra của bước AS1, AS2 (`rux/asmsafe.rux`)

Chạy: `rux/build/ruxc rux/asmsafe.rux asmsafe && ./asmsafe < file.rasm`. Nó báo từng hàm `accepted`, hoặc dòng và luật bị vi phạm. Mã thoát 0 khi mọi hàm được nhận, 1 khi có hàm bị từ chối, 2 khi không đọc được file. Nó không biên dịch hay chạy hàm.

Viết bằng Rux trong `rux/asmsafe.rux` và `rux/asmsafe/`. `ruxc` chứng minh được nó: không có truy cập ngoài vùng trong chính trình kiểm tra. Điều đó chưa chứng minh các luật của nó đúng.

File gồm các bảng `const k: arena u32[64]` và các hàm `asm fn tên(r: [mut] arena T, n: i64) [-> T]`, rồi `requires`, `clobbers`, thân trong `{ }`. Chú thích bắt đầu bằng `;` hoặc `#`.

Lệnh được nhận: `mov movzx lea add sub and or xor not neg inc dec shl shr sar ror rol imul cmp test bswap xchg nop ret jmp push pop`, mọi `jcc`, `rep movs[bwdq]` và `rep stos[bwdq]`. Còn lại bị từ chối.

Kiểm thử:

- `rux/check_asmsafe.sh`: các file `rux/tests/asmsafe/*.rasm`, mỗi luật có chương trình phá luật và có chương trình đúng phải được nhận.
- `python3 rux/tests/asmsafe/fuzz/fuzz.py asmsafe SEED SỐ`: sinh hàm ngẫu nhiên, hàm được nhận thì dịch bằng `gcc` và chạy giữa hai trang cấm. Nó cần `gcc`, không nằm trong gate. Nó bắt được các lỗi cài thử (cho phép lố 1 byte, xử lý sai `sar` 32 bit, cho ghi đè địa chỉ về, không quên ô stack khi bị ghi). Một lỗi cài thử khác (bỏ kiểm thanh ghi giữ từ trên vòng lặp) nó không bắt được, chỉ ca `inv_kept.rasm` bắt.

Quyết định ở bước này:

1. **Trình kiểm tra đứng riêng.** Chưa nối vào trình biên dịch, nên front end và `x64` không đổi. Nối `asm fn` vào chương trình Rux là việc còn lại.
2. **Bộ giải riêng** (khử Fourier-Motzkin trên số nguyên), không dùng nhân: nhân chỉ nhận số trong ±2^24. Bộ giải này thuộc phần phải tin. Nó có thể không chứng minh được điều đúng; khi tràn giới hạn nó bỏ sự kiện.
3. **Một vùng dài tối đa 2^28 byte.**
4. `requires` được coi là đúng. Chưa có nơi gọi nào chứng minh nó. `clobbers` được đọc rồi bỏ qua.
5. So hai con trỏ cùng vùng bằng cách so khoảng cách từ đầu vùng. Điều này giả sử địa chỉ là của chương trình người dùng (dưới 2^63).
6. Nhãn được nhảy ngược tới phải có `invariant`. Thanh ghi không bị ghi từ nhãn đó tới cuối hàm giữ giá trị mang từ trên xuống; đường nhảy về phải trả đúng giá trị ấy.
7. `sar` 32 bit chỉ suy ra được giới hạn khi giá trị dưới 2^31. So có dấu 32 bit cũng vậy.
8. `call` bị từ chối với A12 (bước AS4).

Quyết định ở bước AS2:

9. **Không phải khai khung stack.** Trình kiểm tra tự tính độ sâu qua `push`, `pop`, `sub rsp, N`, `add rsp, N` và `mov rsp, reg` (reg là một chỗ biết trước trong khung). Khung tối đa 4096 byte, `N` chia hết cho 8. Mọi đường vào một nhãn phải cùng độ sâu; `ret` phải ở độ sâu 0.
10. Truy cập stack phải nằm trong `[rsp, rsp lúc vào)`: không đụng địa chỉ về, không dùng vùng dưới `rsp`.
11. **Không phải khai ô cất (thay A15 trong bản đề xuất).** Một ô 8 byte ghi ở chỗ biết trước thì được nhớ (con trỏ vẫn là con trỏ khi đọc lại) cho tới khi có lệnh ghi có thể chạm nó, hoặc `rsp` lên trên nó. Qua nhãn nhảy ngược, ô từ trên xuống được giữ; đường nhảy về phải trả đúng giá trị. Tối đa 24 ô; ô thứ 25 trở đi không được nhớ.
12. `rep movs`, `rep stos` cần chứng minh `0 <= rcx` và cả `rcx` phần tử nằm trong vùng ở `rsi`, `rdi` (kể cả khi `rcx = 0`). Cờ hướng luôn xóa vì `std` không có trong danh sách.

## 12. Mã máy, và việc còn dở: dùng `asm fn` trong chương trình Rux

Đã có: `rux/asmsafe/encode.rux` viết mã x86-64 cho hàm được nhận (`./asmsafe hex < file.rasm` in ra dạng hex). `python3 rux/tests/asmsafe/fuzz/enc.py asmsafe SEED SỐ` so từng byte với GNU `as`: 205.000 lệnh, không khác lệnh nào. `enc.py` cần `as` và `objdump`, không nằm trong gate.

Chưa có: chương trình Rux chưa viết được `asm fn`. Chưa file nào của trình biên dịch được sửa cho việc này. Dừng ngày 02/01/2027 để chuyển sang FTLC.

Cách làm đã chọn (mới khảo sát mã, chưa thử):

1. Bộ tách từ (`rx/base.rux`) gặp `asm fn` thì lấy cả thân `{ }` làm một từ. Một lượt viết lại, như `rx/synth.rux`, đổi mỗi `asm fn` thành `extern "asm" fn TÊN__asm(...)` và một hàm Rux cùng đầu hàm, thân là `return TÊN__asm(mut(d, 0, len(d)), ...)`. Nhờ vậy `requires` được chứng minh ở nơi gọi, và được kiểm lúc chạy khi build không chứng minh, mà không cần mã mới.
2. Dòng `ffi` của `.rul` mang `lib="asm"` và `sym="<dòng>:<mã nguồn đã thoát ký tự>"`. `am` và `vfy` hiện giới hạn `sym` là tên C tối đa 128 byte: phải nới cho `lib="asm"`. Lời gọi cần `cap ffi` (`cap auto` tự thêm).
3. **D-N56 (đã quyết, chưa làm):** `requires` của `asm fn` được dùng `len(r)` của tham số vùng. Sửa `rp_ctr` và `ob_reg_arg`. Chỗ nguy hiểm: ở nơi gọi, tên tham số phải được đổi sang vùng thật của đối số. Nếu không, nó có thể trùng tên một vùng của người gọi và chứng minh sai mà không báo gì.
4. Từ chối vùng có `max * cỡ phần tử` quá 2^28 byte (giả thiết 3 ở mục 11), và vùng có kiểu phần tử khác khai báo của `asm fn`.
5. `x64`: kiểm tra lại mã nguồn bằng `asmsafe`, so số và loại tham số với dòng `ffi`, mã hóa, gọi bằng `call rel32`, không thêm `DT_NEEDED`. PE, `--shared` và các backend khác từ chối.
6. Ca thử cần có: `requires n + 1 <= len(r)` với `n` rất lớn; vùng của người gọi trùng tên tham số; cùng một vùng vừa `mut` vừa chỉ đọc; sai kiểu phần tử. Build không chứng minh chỉ kiểm `requires` lúc chạy, với số học quay vòng, nên không nằm trong phạm vi an toàn.
