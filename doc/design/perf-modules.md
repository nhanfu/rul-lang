# Đo thêm module của FTLC, và ba sửa đổi ở backend

Ngày 29/12/2026, nhánh `claude/perf-modules` (đã gộp `claude/perf-ftlc` đến bản có `perf-liveness`). Bổ sung cho `perf-ftlc.md`.

## Sáu module mới

| Module | FTLC | Kiểm việc gì |
|---|---|---|
| `lexer` | `front/lexer_raw.cpp` | quét byte, bảng băm tên |
| `hashmap` | `rt/prelude/unordered.hpp` | chèn, tìm, xóa |
| `domtree` | `ir/cfg.cpp` | cây dominator, độ sâu vòng lặp |
| `regalloc` | `backend/regalloc.cpp` (`local_scan`) | khoảng sống, đuổi thanh ghi |
| `lvn` | `ir/lvn.cpp` | đánh số giá trị |
| `interp` | `front/sema_consteval.cpp` | `switch`, đệ quy, gọi hàm |

## Cách đo

Máy ảo 4 CPU x86_64. GCC trên máy là 13, cũ hơn mức header FTLC yêu cầu, nên cột C++ dùng Clang 18 (`CXX=clang++`). `ftlc` 0.5.0 (`cc98f0d`) được dựng bằng Clang 18 sau khi viết lại tại chỗ hai cấu trúc làm Clang lỗi (lambda `this auto` đệ quy và một phép gán qua toán tử điều kiện); bản sửa đó không nằm trong repo này.

```sh
sh rux/bootstrap.sh
CXX=clang++ python3 examples/ftlc/run.py FTLC_CHECKOUT --ftlc=PATH_TO_FTLC --reps=15
```

## Số đo

Trung vị 15 lần. "Trước" là `perf-ftlc` lúc tách sáu module ra, "perf-ftlc" là đầu nhánh đó khi gộp lần cuối.

| Module | clang -O2 | clang -O3 | ftlc | Rux trước | perf-ftlc | nhánh này |
|---|---:|---:|---:|---:|---:|---:|
| domtree | 73 ms | 71 ms | 69 ms | 89 ms | 92 ms | 86 ms |
| hasher | 72 ms | 70 ms | 55 ms | 73 ms | 69 ms | 69 ms |
| hashmap | 114 ms | 115 ms | 117 ms | 133 ms | 143 ms | 135 ms |
| intarith | 18 ms | 18 ms | 24 ms | 32 ms | 31 ms | 28 ms |
| interp | 129 ms | 123 ms | 118 ms | 558 ms | 562 ms | 208 ms |
| lexer | 81 ms | 80 ms | 77 ms | 123 ms | 120 ms | 112 ms |
| liveness | 25 ms | 25 ms | 27 ms | 44 ms | 33 ms | 32 ms |
| lvn | 91 ms | 90 ms | 98 ms | 142 ms | 140 ms | 122 ms |
| regalloc | 93 ms | 93 ms | 99 ms | 157 ms | 153 ms | 132 ms |
| scan | 67 ms | 67 ms | 56 ms | 69 ms | 70 ms | 71 ms |
| sha256 | 512 ms | 511 ms | 275 ms | 309 ms | 300 ms | 297 ms |

## Đã sửa

- `switch` (`BrTable`) đi qua backend tối ưu: chuỗi so sánh khi ít nhánh, bảng nhảy khi nhiều.
- Gọi hàm (`x6/ocall`): quyết định inline và kiểm tra ngăn xếp theo từng hàm trên đồ thị gọi, thay vì tắt inline cho cả chương trình khi có một hàm đệ quy; lời gọi rẻ hơn.
- Tối ưu cục bộ (`x6/olocal`): đánh số giá trị, bỏ kiểm tra biên lặp lại, giữ địa chỉ arena trong `rcx`/`rdx`, `lea`.

Chỗ phải nối khi gộp với `x6/oguard` (perf-liveness):

- `oguard` chạy trước `olocal`: `olocal` đưa hằng cộng vào địa chỉ, điều mà phép suy khoảng của `oguard` không đọc.
- `oguard` không nhận vòng lặp có `switch`, vì bảng nhảy có cạnh mà nó không liệt kê.
- Lệnh kiểm tra ngăn xếp của hàm được inline đổi tên thành `I_STACK` (trùng tên `I_GUARD`).

`rux/tests/spurious/slow_send.rux` chạy vòng lặp dài gấp ba: mã nhanh hơn làm chương trình thoát trước khi `wake.gdb` kịp can thiệp sau một giây.

## Chưa làm

- Cấp phát thanh ghi (chia khoảng sống, thanh ghi thứ 11) đã thử, không gộp: chỉ `lexer` nhanh lên rõ, và `rcx` đang được mã khác coi là trống.
- Còn chậm: `interp` (kiểm tra ngăn xếp, lưu thanh ghi, nạp địa chỉ arena), `intarith`, `lexer` (không có phép phân loại 16 byte, một `var` một chỗ ở suốt đời), `regalloc`.
- Ngôn ngữ còn thiếu: phần tử arena `i32`/`f32`, `ctz`, `min`/`max` số nguyên, tên `const` làm nhãn `case`.
- Lỗi thấy mà chưa sửa: cảnh báo sai "is written by the called function" khi hàm được gọi chỉ `load_le64`.
- `&&` không ngắn mạch vẫn dễ gây lỗi: một lỗi trap 71 lúc gộp đến từ đó.
- Chưa chạy gate `aarch64`, `windows`, `macos`, `zig`, các gate cần Lean; chưa làm mới seed.
