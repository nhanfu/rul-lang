# FTLC `intarith.h` viết lại bằng Rux

Module đầu tiên của việc so sánh code C/C++ (project [rysana-os/ftlc](https://github.com/rysana-os/ftlc), commit `1786465`, version 0.4.28) với code Rux.

- Gốc: `src/front/intarith.h` (38 dòng): hàm `Ftl::int_op`, tính `+ - * / % << >>` trên số nguyên có cờ undefined behaviour (tràn số, chia 0, dịch ngoài phạm vi). Được dùng trong constant folding (`src/front/sema_consteval.cpp`).
- Port: `intarith.rux`, gồm `int_v` (giá trị), `int_ub` (cờ UB) và phần driver kiểm thử.

## Kết quả

`sh examples/ftlc/intarith/compare.sh SRC` chạy trong WSL: build bản Rux bằng `rulc`, build bản C++ gốc (không sửa) bằng `g++ -O2`, cùng sinh 1.000.000 trường hợp (xorshift64, có giá trị biên), băm kết quả và so.

| | C++ (FTLC gốc) | Rux (port) |
|---|---|---|
| Dòng code của hàm | 38 | 232 (kèm driver: 325) |
| Hash của 1.000.000 trường hợp | `546356888562045893` | `546356888562045893` (giống) |
| Thời gian chạy | 73 ms | 729 ms |
| Kích thước binary | 16 KB | 25 KB |

Kiểm tra độ nhạy: đổi `>>s` (dịch số học) thành `>>` (logic) trong bản Rux làm hash đổi thành `1626520896597362539`. Harness phát hiện được lỗi này.

Thời gian không phải phép so sánh công bằng về trình biên dịch: g++ `-O2` so với rux chưa có tối ưu. Phần lớn thời gian Rux nằm ở `udiv`, một vòng lặp 64 bước cho mỗi phép chia không dấu.

## Vì sao code Rux dài hơn

Các điểm sau là giới hạn của Rux hoặc quy định của verifier, không phải lỗi của thuật toán:

1. **Không có struct làm giá trị trả về.** C++ trả `{v, ub}`; Rux tách thành `int_v` và `int_ub`, cùng tham số.
2. **Tối đa 4 tham số mỗi hàm.** Ba cờ `u`, `neg`, `bits` gộp vào `cfg = bits * 4 + neg * 2 + u`.
3. **Không có u64.** Phép chia và so sánh không dấu viết lại: `udiv` theo từng bit, `<u`, `>>` (logic), `>>s` (số học).
4. **Không có builtin tràn số.** Kiểm tra tràn bằng bit (`(a ^ r) & (b ^ r) < 0`) cho cộng, bằng chia ngược cho nhân.
5. **Verifier yêu cầu chứng minh không tràn khi chia.** `x / -1` với `x = INT64_MIN` là lỗi. Rux không suy được `divisor != -1` từ `if`, nên `mul_ovf`, `sdiv`, `srem` tách nhánh theo dấu của số chia (`0 < b` hoặc `b < -1`).
6. **Chỉ số mảng và `sys_write` phải được chứng minh trong biên.** Vòng lặp in số có `@bound` và `invariant`; in 20 chữ số cố định rồi bỏ số 0 đầu, thay cho vòng lặp đảo ngược.
7. **`main` kết thúc bằng `sys_exit(0)`, không `return 0`.** Chương trình rux native có `return` sẽ ghi thêm 8 byte kết quả ra stdout (đã xác nhận: 8 byte `\0`).

## Phạm vi

- Chỉ port độ rộng `bits` 8, 16, 32, 64. Số nguyên `BitInt` trên 64 bit của C++ không port.
- Hàm C++ `int_op` nhận `char op`; Rux nhận mã số `OP_ADD` đến `OP_SHR` (0 đến 6) theo thứ tự `+ - * / % l r`.
- Chưa có test đơn vị từng nhánh. Kiểm tra bằng hash trên 1.000.000 trường hợp cộng với đột biến một toán tử.

## Chạy lại

```sh
# trong WSL, ở thư mục gốc của repo (cần rux/build đã có: sh rux/bootstrap.sh)
git clone https://github.com/rysana-os/ftlc /tmp/ftlc-src
sh examples/ftlc/intarith/compare.sh /tmp/ftlc-src
```
