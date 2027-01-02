# Rux: đặc tả an toàn bộ nhớ (bản nháp 1, 02/01/2027)

Lời hứa cần đạt: **chương trình build được thì không đọc, không ghi ra ngoài vùng nhớ của nó, và không dùng vùng nhớ đã trả.** Hôm nay Rux chưa giữ được lời hứa này ở mọi chỗ; bảng dưới ghi rõ chỗ nào giữ được.

Bản này viết từ tài liệu và một phần mã của trình kiểm tra. Các bảng đã được chạy thử ngày 02/01 (cột Test). Phạm vi: bản build mặc định (có chứng minh) trên x86-64. `--dev` và `--allow-unverified` không thuộc phạm vi.

Các mức:

- **Chặn:** trình biên dịch từ chối chương trình.
- **Lúc chạy:** chưa chặn khi biên dịch; chương trình dừng bằng trap, không ghi hay đọc bậy.
- **Chưa:** chưa có gì chặn.
- **Chưa rà:** chưa ai kiểm, không được coi là an toàn.
- **Tin cậy:** phải tin, trình biên dịch không kiểm được.

## 1. Mô hình bộ nhớ

Rux không có heap, và mã Rux không cầm con trỏ. Mọi bộ nhớ là vùng có tên (`arena`), khai báo kiểu phần tử và kích thước tối đa. Truy cập chỉ qua chỉ số. Khối `data` là hằng chỉ đọc. Giá trị `u32x4` chỉ sống trong hàm tạo ra nó.

## 2. Truy cập ngoài biên

Cột Test là file `rux/tests/rux/memspec_<tên>.rux`: một chương trình cố phá luật của dòng đó.

| # | Cách sai | Luật | Mức | Test |
|---|---|---|---|---|
| M1 | `r[i]` với `i` ngoài vùng | phải chứng minh `0 <= i < len(r)`; dựa vào `requires` thì mỗi nơi gọi phải chứng minh | Chặn | `m1_index` |
| M2 | đọc, ghi nhiều byte một lần (`load_le32`, `store_le64`, `u32x4`) | cả khoảng phải được chứng minh nằm trong vùng | Chặn | `m2_wide_wrap` |
| M3 | khoảng đưa cho `sys_*`, `res_*`, `find_byte`, buffer của `extern`, cột của `kernel fn` | khoảng được chứng minh sau khi mọi đối số đã tính | Chặn | `m3_range` |
| M4 | `a[i] = f()` mà `f` làm `a` ngắn lại | chứng minh lại chỉ số sau vế phải | Chặn | `m4_table` |
| M5 | hàm được gọi đổi độ dài vùng qua tham số | người gọi quên độ dài cũ, phải kiểm lại | Chặn | `m5_table` |
| M6 | chỉ số bị tràn số | chỉ tin kết quả phép tính khi toán hạng nằm trong khoảng ±2^24 | Chặn | `m6_overflow` |
| M7 | đọc khối `data` ngoài biên | chỉ số có `@bound` thì chứng minh; còn lại kiểm lúc chạy (trap 71) | Lúc chạy | `m7_data` |
| M8 | `gather`: chỉ số lấy từ dữ liệu | kiểm lúc chạy (trap 71) | Lúc chạy | `m8_gather` |
| M9 | chuỗi đưa cho C thiếu byte 0 cuối (`nul()`) | kiểm lúc chạy | Lúc chạy | `m9_nul` |
| M10 | `sha256_try` với vùng quá ngắn | kiểm lúc chạy (trap 71) | Lúc chạy | `m10_sha` |
| M11 | cột và pipeline trên vùng đã đổi độ dài | số hàng của cột được chứng minh theo độ dài hiện tại; pipeline chỉ chạy trên vùng độ dài cố định | Chặn | `m11_column` |

## 3. Vòng đời vùng nhớ

| # | Cách sai | Luật | Mức | Test |
|---|---|---|---|---|
| L1 | dùng sau `drop`, `move`, `send` | mỗi vùng có trạng thái còn giữ hay đã trả, xét trên mọi nhánh và vòng lặp | Chặn | `l1_use_after_move` |
| L2 | `drop` hai lần | như trên | Chặn | `l2_double_drop` |
| L3 | ghi, `drop`, `grow` khi vùng đang cho mượn (`lease`) | cấm trong khối `lease` | Chặn | `l3_lease_table` |
| L4 | `new`, `grow` vượt kích thước tối đa khai báo | phải chứng minh `min <= n <= max` | Chặn | `l4_grow_wrap` |
| L5 | `new`, `grow` sau `move`, khi bộ đệm đang giữ nhỏ hơn | dung lượng đi theo bộ đệm; vượt thì trap 74, giữ cả trong bản đã chứng minh (D-P128, sửa 02/01) | Lúc chạy | `l5_move_new`, `l5_move_grow` |
| L6 | đọc ô chưa ghi (ví dụ thấy dữ liệu cũ sau `drop` rồi `new`) | runtime cấp lại ô là 0; đã thử `new`, `free` rồi `grow`, `move`, `recv`, chưa chứng minh | Lúc chạy | `l6_reuse_zero` |
| L7 | dùng lại chỉ số đã trả về pool | là lỗi logic, không ra ngoài vùng | Chưa | `l7_pool_reuse` |
| L8 | arena của record, tham số `own`, struct `opaque` | record và `own` theo cùng luật L1 đến L3; struct `opaque` chưa thử | Chặn | `l8_record`, `l8_own` |

## 4. Nhiều task, nhiều thread

| # | Cách sai | Luật | Mức | Test |
|---|---|---|---|---|
| C1 | hai task cùng ghi một vùng (data race) | mỗi task có bản vùng riêng; `send` chép dữ liệu | Chặn | `c1_race` |
| C2 | đưa coroutine sang thread khác | từ chối | Chặn | `c2_handle` |
| C3 | coroutine dùng độ dài đã kiểm trước khi tạm treo | quên độ dài khi treo | Chặn | `c3_length` |
| C4 | hủy task, `select`, đóng hàng đợi | future phải được `io_await` hoặc hủy đúng một lần; nhận khi hàng rỗng hay đã đóng trả mã trạng thái; `recv_val` không có giá trị dừng bằng trap 77 | Chặn (future), Lúc chạy (77) | `c4_recv_val` |

## 5. Biên với bên ngoài

| # | Cách sai | Luật | Mức | Test |
|---|---|---|---|---|
| E1 | đưa cho hàm C độ dài lớn hơn vùng | tham số `bytes(k)` phải nằm trong buffer; hằng thì chặn, biến thì kiểm lúc chạy. Độ dài buffer tính theo phần tử, nên với arena `i64` luật chặt hơn cần thiết | Lúc chạy | `e1_const`, `e1_count` |
| E2 | bản thân hàm C | Rux không thấy bên trong | Tin cậy | không thử được |
| E3 | thư viện `--shared`: C đưa buffer vào | `buf_mut` chạy trên bản sao; độ dài C khai là đúng hay sai thì không kiểm được | Tin cậy | `shared/buf_mut` (bản sao) |
| E4 | thư viện `--shared`: hàm export | chưa chứng minh hết, vẫn giữ các kiểm tra lúc chạy; trap là mã trạng thái của lời gọi. Còn hở: `requires` sai làm tắt cả chương trình gọi (mã 63) | Lúc chạy | `shared/memspec_e4_index` |

## 6. Gọi hàm và kiểu

| # | Cách sai | Luật | Mức | Test |
|---|---|---|---|---|
| F1 | gọi qua bảng hàm với chỉ số ngoài bảng | phải chứng minh chỉ số nằm trong bảng | Chặn | `f1_table` |
| F2 | đệ quy làm tràn stack | không có `DIVERGE`: đệ quy phải có `@depth(N)` và tổng stack được chứng minh. Có `DIVERGE` (kể cả do `cap auto` tự thêm): mỗi khung hàm so con trỏ stack với đáy được phép, sâu quá thì trap 78 (Linux x86-64; D-P129) | Chặn, hoặc Lúc chạy | `f2_deep`, `f2_task`, `f2_table`, `f2_within` |
| T1 | ép kiểu làm mất giá trị (`u8(x)`) | phải chứng minh `x` vừa kiểu. Riêng `f32(x)` làm tròn, số quá lớn thành vô cực | Chặn | `t1_cast` |
| T2 | `f64` sang `i64` khi NaN hoặc quá lớn | bắt dùng `i64_sat` | Chặn | `t2_f64` |

## 7. Phần phải tin

Những phần sau mà sai thì bảng trên không còn đúng:

- Bộ sinh điều cần chứng minh (`rux/rx`). Hôm nay đã tìm và vá bốn lỗ ở đây và ở mã sinh ra (M4, M5, M7 đến M9).
- Nhân chứng minh. Các luật suy diễn của nó được chứng minh bằng Lean (trừ vài luật chưa dùng), còn mã của nhân thì không.
- `vfy`, `asm`, `x64` và runtime. So với mô hình ngữ nghĩa Lean mới khớp trên 83 trong 1069 ca.
- Hàm C bên ngoài, hệ điều hành, CPU.

Trên x86-64, bản có chứng minh không còn kiểm biên lúc chạy (trừ M7 đến M10 và phép so dung lượng của L5). Chứng minh là lớp chặn duy nhất, nên một lỗ trong nó là ghi bậy thật.

Chưa rà: `aarch64`, wasm, Windows, macOS (gồm cả việc các đích này có giữ kiểm tra M7 đến M10 và F2 không).

## 8. Việc tiếp theo, rủi ro cao trước

1. E4: `requires` sai trong hàm export phải trả mã 63 làm trạng thái, không tắt chương trình gọi.
2. `coro_resume` trong chương trình không có `coro fn` làm front end sập (segfault) thay vì báo lỗi.
3. `aarch64`, wasm, Windows: rà lại, gồm các kiểm tra của M7 đến M10 và F2.
4. M7, M8: chứng minh khi biên dịch thay cho trap.

Phần không crash (chia cho 0, tràn số, treo, deadlock) và luật cho assembly là hai phần riêng, viết sau.
