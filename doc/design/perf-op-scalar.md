# Đo và tối ưu opcode vô hướng trong backend x86_64

Nhánh `claude/perf-op-scalar`, gộp `claude/perf-ftlc` tại `5be97cb2`. Phạm vi: hằng số, biến cục bộ, ALU vô hướng (`i64`, `u8`, mask, `f64`), `Cast`, `RoundF32`, `MulHiU`, `DivU`, `RemU`, `RotR32`.

## Đã sửa

- `f64`: `Add`, `Sub`, `Mul`, `Div`, so sánh, `Cast` và `RoundF32` trước đây đi qua bộ sinh mã cũ (cất hết thanh ghi ra stack quanh mỗi node). Nay là lệnh của backend tối ưu (`x6/osse`), giá trị nằm trong `xmm6..xmm15`.
- Chia và lấy dư cho hằng, có dấu và không dấu, không còn `idiv`/`div` (`x6/odiv`). Chia cho 0 và -1 giữ đường cũ nên trap như trước.
- `u8 -> f64` (và mask) trước đây bị từ chối; nay chạy được ở cả hai bộ sinh mã.
- Sửa lỗi có sẵn: gộp hằng cho phép dịch `u8` lấy 6 bit thấp của số lần dịch, mã chạy lấy 3 bit (`tests/x64/u8_fold.rul`).
- Nhỏ: `x + 0` thành bản chép, `x * 3/5/9` và `shl` rồi cộng thành `lea`, `and/or/xor` của `u8` không cần cắt 8 bit, so sánh ghi thẳng vào thanh ghi đã xóa, `!(a < b)` đảo mã điều kiện.

## Cách đo

```sh
sh rux/bootstrap.sh
python3 tools/perf/bench_scalar.py rux/build [--extra=base=DIR]
python3 tools/perf/fuzz_scalar.py BUILD_KHÔNG_TỐI_ƯU rux/build 1 30000
```

Mỗi ca là vòng lặp 8 phép nối tiếp; bản C (gcc 13.3, `-O2`/`-O3`) có rào `asm volatile` giữa các phép để mỗi phép vẫn là một lệnh. Đầu ra của Rux và C phải giống nhau. Đơn vị: ns mỗi phép (tính cả phần vòng lặp chia 8), máy ảo Xeon 2,1 GHz dùng chung, dao động khoảng 10%, riêng vài ca phụ thuộc vị trí mã (căn lề) dao động hơn. `u8` viết bằng `.rul` vì Rux không có số học `u8`. `gốc` là `claude/perf-ftlc` tại `5be97cb2`.

## Kết quả

| Ca | Opcode | Lane | Rux | gốc | gcc -O2 | gcc -O3 |
|---|---|---|---:|---:|---:|---:|
| const32 | ConstI64 | i64 | 0.33 | 0.32 | 0.34 | 0.34 |
| const64 | ConstI64 | i64 | 0.33 | 0.32 | 0.34 | 0.34 |
| local_copy | LocalGet/Set | i64 | 0.22 | 0.36 | 0.09 | 0.09 |
| add_var | Add | i64 | 0.32 | 0.33 | 0.35 | 0.34 |
| add_imm | Add | i64 | 0.33 | 0.32 | 0.34 | 0.34 |
| sub_var | Sub | i64 | 0.32 | 0.32 | 0.34 | 0.34 |
| sub_imm | Sub | i64 | 0.32 | 0.32 | 0.34 | 0.34 |
| mul_var | Mul | i64 | 0.95 | 0.95 | 0.97 | 0.97 |
| mul_imm | Mul | i64 | 0.95 | 0.94 | 0.97 | 0.97 |
| and_var | BitAnd | i64 | 0.32 | 0.33 | 0.34 | 0.35 |
| and_imm | BitAnd | i64 | 0.33 | 0.33 | 0.35 | 0.34 |
| or_var | BitOr | i64 | 0.33 | 0.32 | 0.34 | 0.34 |
| or_imm | BitOr | i64 | 0.32 | 0.32 | 0.34 | 0.34 |
| xor_var | BitXor | i64 | 0.32 | 0.32 | 0.34 | 0.34 |
| xor_imm | BitXor | i64 | 0.33 | 0.32 | 0.35 | 0.34 |
| mul_8 | Mul | i64 | 0.64 | 0.68 | 0.66 | 0.65 |
| mul_3 | Mul | i64 | 0.64 | 1.20 | 0.66 | 0.66 |
| mul_10 | Mul | i64 | 0.95 | 1.19 | 0.97 | 0.97 |
| and_u32 | BitAnd | i64 | 0.33 | 0.32 | 0.66 | 0.65 |
| and_big | BitAnd | i64 | 0.64 | 0.64 | 0.66 | 0.66 |
| shl_var | Shl | i64 | 0.66 | 0.66 | 1.09 | 1.09 |
| shl_imm | Shl | i64 | 0.64 | 0.68 | 0.65 | 0.66 |
| shr_var | ShrU | i64 | 0.63 | 0.64 | 0.65 | 0.66 |
| shr_imm | ShrU | i64 | 0.64 | 0.64 | 0.65 | 0.66 |
| sar_var | ShrS | i64 | 0.64 | 0.64 | 0.66 | 0.65 |
| sar_imm | ShrS | i64 | 0.64 | 0.64 | 0.66 | 0.66 |
| xorshl | Shl | i64 | 0.64 | 0.64 | 0.66 | 0.65 |
| div_var | Div | i64 | 5.13 | 5.13 | 5.38 | 5.37 |
| rem_var | Rem | i64 | 6.38 | 6.38 | 6.61 | 6.59 |
| div_2 | Div | i64 | 1.32 | 1.60 | 1.40 | 1.40 |
| rem_2 | Rem | i64 | 1.62 | 1.95 | 1.71 | 1.70 |
| div_8 | Div | i64 | 1.62 | 1.63 | 1.59 | 1.60 |
| rem_8 | Rem | i64 | 1.94 | 1.94 | 2.04 | 2.03 |
| div_7 | Div | i64 | 2.26 | 2.57 | 2.34 | 2.34 |
| rem_7 | Rem | i64 | 3.51 | 3.81 | 3.58 | 3.59 |
| div_10 | Div | i64 | 2.24 | 2.58 | 2.34 | 2.33 |
| rem_10 | Rem | i64 | 3.50 | 3.82 | 3.59 | 3.59 |
| div_1000000007 | Div | i64 | 2.56 | 2.87 | 2.64 | 2.65 |
| rem_1000000007 | Rem | i64 | 3.81 | 4.11 | 3.90 | 3.90 |
| div_-7 | Div | i64 | 2.24 | 5.07 | 2.35 | 2.35 |
| rem_-7 | Rem | i64 | 3.51 | 6.31 | 3.58 | 3.56 |
| divu_var | DivU | i64 | 4.84 | 4.81 | 5.01 | 5.00 |
| remu_var | RemU | i64 | 6.06 | 6.05 | 6.24 | 6.28 |
| divu_8 | DivU | i64 | 0.68 | 4.76 | 0.77 | 0.77 |
| remu_8 | RemU | i64 | 0.69 | 6.01 | 0.77 | 0.77 |
| divu_7 | DivU | i64 | 2.87 | 4.76 | 2.99 | 2.98 |
| remu_7 | RemU | i64 | 4.14 | 5.99 | 4.22 | 4.23 |
| divu_10 | DivU | i64 | 1.95 | 4.74 | 2.04 | 2.04 |
| remu_10 | RemU | i64 | 3.20 | 5.96 | 3.27 | 3.29 |
| divu_1000000007 | DivU | i64 | 1.95 | 4.75 | 2.03 | 2.03 |
| remu_1000000007 | RemU | i64 | 3.19 | 5.98 | 3.29 | 3.28 |
| mulhi_var | MulHiU | i64 | 1.57 | 1.57 | 1.59 | 1.59 |
| mulhi_imm | MulHiU | i64 | 1.57 | 1.57 | 1.59 | 1.59 |
| rotr_var | Rotr32 | i64 | 0.64 | 0.64 | 0.66 | 0.66 |
| rotr_imm | Rotr32 | i64 | 0.64 | 0.64 | 0.66 | 0.66 |
| cmpgt_var | CmpGt | i64 | 1.26 | 1.26 | 0.97 | 0.98 |
| cmpgt_imm | CmpGt | i64 | 1.26 | 1.26 | 0.98 | 0.97 |
| cmpgt_br | CmpGt | i64 | 0.25 | 0.25 | 0.72 | 0.72 |
| cmplt_var | CmpLt | i64 | 1.26 | 1.26 | 0.97 | 0.97 |
| cmplt_imm | CmpLt | i64 | 1.26 | 1.26 | 0.97 | 0.97 |
| cmplt_br | CmpLt | i64 | 0.27 | 0.27 | 0.72 | 0.72 |
| cmpeq_var | CmpEq | i64 | 1.26 | 1.26 | 0.97 | 0.97 |
| cmpeq_imm | CmpEq | i64 | 1.26 | 1.26 | 0.97 | 0.97 |
| cmpeq_br | CmpEq | i64 | 0.33 | 0.32 | 0.67 | 0.67 |
| cmpltu_var | CmpLtU | i64 | 1.26 | 1.26 | 0.66 | 0.65 |
| cmpltu_imm | CmpLtU | i64 | 1.26 | 1.26 | 1.28 | 1.25 |
| cmpltu_br | CmpLtU | i64 | 0.32 | 0.32 | 0.70 | 0.70 |
| masknot_val | MaskNot | mask | 1.26 | 1.55 | 0.97 | 0.97 |
| masknot_br | MaskNot | mask | 0.25 | 0.25 | 0.72 | 0.71 |
| cmpne_val | MaskNot | mask | 1.26 | 1.57 | 0.97 | 0.97 |
| cmple_val | MaskNot | mask | 1.26 | 1.57 | 0.97 | 0.97 |
| maskand_val | MaskAnd | mask | 1.34 | 1.90 | 1.41 | 1.41 |
| maskor_val | MaskOr | mask | 1.33 | 1.90 | 1.72 | 1.72 |
| maskand_br | MaskAnd | mask | 0.71 | 0.73 | 0.55 | 0.55 |
| cast_u8 | Cast | i64>u8>i64 | 0.64 | 0.64 | 0.65 | 0.66 |
| cast_mask | Cast | mask>i64 | 1.57 | 1.57 | 1.29 | 1.29 |
| fconst | ConstF64 | f64 | 0.65 | 2.34 | 0.69 | 0.69 |
| fadd | Add | f64 | 0.65 | 2.22 | 0.69 | 0.68 |
| fsub | Sub | f64 | 0.65 | 2.21 | 0.69 | 0.69 |
| fmul | Mul | f64 | 0.97 | 2.21 | 1.00 | 1.00 |
| fdiv | Div | f64 | 4.38 | 5.64 | 4.35 | 4.43 |
| fmadd | Mul | f64 | 1.89 | 4.38 | 1.93 | 1.94 |
| fpoly | Mul | f64 | 3.76 | 9.06 | 3.76 | 3.80 |
| flocal | LocalGet/Set | f64 | 0.34 | 1.65 | 0.37 | 0.37 |
| fcmpgt_val | CmpGt | f64 | 0.85 | 3.63 | 0.79 | 0.78 |
| fcmpgt_br | CmpGt | f64 | 0.66 | 3.38 | 0.68 | 0.70 |
| fcmplt_val | CmpLt | f64 | 0.85 | 3.63 | 0.78 | 0.78 |
| fcmplt_br | CmpLt | f64 | 0.64 | 3.32 | 0.68 | 0.69 |
| fcmpeq_val | CmpEq | f64 | 0.76 | 3.63 | 0.80 | 0.79 |
| fcmpeq_br | CmpEq | f64 | 0.65 | 3.36 | 0.68 | 0.68 |
| i2f | Cast | f64 | 0.63 | 3.65 | 0.68 | 0.68 |
| f2i | Cast | f64 | 0.96 | 3.37 | 0.99 | 1.00 |
| f32round | Cast | f64 | 4.37 | 6.53 | 4.37 | 4.42 |
| u8_add | Add | u8 | 0.33 | 0.64 | 0.34 | 0.34 |
| u8_sub | Sub | u8 | 0.33 | 0.64 | 0.34 | 0.34 |
| u8_mul | Mul | u8 | 0.95 | 1.26 | 0.97 | 0.96 |
| u8_and | BitAnd | u8 | 0.32 | 0.64 | 0.34 | 0.34 |
| u8_or | BitOr | u8 | 0.32 | 0.64 | 0.34 | 0.34 |
| u8_xor | BitXor | u8 | 0.32 | 0.64 | 0.34 | 0.34 |
| u8_shl | Shl | u8 | 0.64 | 1.14 | 0.66 | 0.66 |
| u8_shr | ShrU | u8 | 0.64 | 1.22 | 0.96 | 0.97 |
| u8_div | Div | u8 | 5.36 | 5.70 | 6.08 | 6.07 |
| u8_rem | Rem | u8 | 6.61 | 6.94 | 7.02 | 7.00 |
| u8_div_7 | Div | u8 | 2.56 | 5.67 | 2.95 | 2.96 |
| u8_cmpgt | CmpGt | u8 | 1.26 | 1.56 | 0.66 | 0.66 |
| u8_cmplt | CmpLt | u8 | 1.26 | 1.57 | 0.66 | 0.66 |
| u8_cmpeq | CmpEq | u8 | 1.26 | 1.57 | 0.97 | 0.97 |

## Còn chậm hơn C

| Ca | Rux so với gcc -O2 | Vì sao |
|---|---|---|
| so sánh lấy giá trị (`x + i64(a < b) + z`) | khoảng 1,3 lần (`u8`, `<u` với biến: 1,9 lần) | gcc đổi thứ tự phép cộng để chuỗi phụ thuộc ngắn hơn; backend giữ nguyên thứ tự node |
| `mask -> i64` | 1,2 lần | cùng lý do |
| `&&` dùng để rẽ nhánh | 1,3 lần | hai `setcc` rồi `and`, `test` |
| sao chép biến cục bộ | 2 lần (0,2 ns) | cấp phát thanh ghi không tách khoảng sống nên còn vài lệnh `mov` |

## Chưa làm

- `aarch64`, `wasm`, Windows PE và shared library không đổi.
- Chương trình không qua backend tối ưu (kernel dạng cột, `br_table`, `call_table`) không đổi.
- `-x` của `f64` trong Rux hạ thành `0.0 - x`, nên `-0.0` ra `+0.0`. Lỗi ở front end, chưa sửa.
