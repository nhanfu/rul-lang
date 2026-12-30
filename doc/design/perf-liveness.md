# Tối ưu `liveness`: kiểm tra biên và chỉ số trong vòng lặp

Viết ngày 2026-12-29 trên nhánh `claude/perf-liveness`, tách từ `claude/perf-ftlc` tại `2afb65e7`. Bổ sung cho `perf-ftlc.md`.

## 1. Chỗ chậm

Hai vòng trong của `solve` (`examples/ftlc/liveness`) chiếm phần lớn lệnh máy: gộp `live_out |= live_in` và tính lại `live_in`. Chỉ số của chúng là `base + j` hoặc `x * WORDS + j`. Backend khi đó:

- kiểm tra biên ở mỗi lần đọc, ghi, kể cả cùng một chỉ số ở bốn arena dài bằng nhau;
- tính lại `base + j` cho từng lần truy cập, và `x * WORDS` ở mỗi lượt;
- đọc địa chỉ arena từ bảng ở mỗi lần truy cập;
- nhảy hai lần mỗi lượt (kiểm tra ở đầu, `jmp` ở cuối).

## 2. Đã làm

File mới `rux/x6/oguard.rux`, chạy sau `x6/oloop` và trước `x6/ora`:

| Bước | Việc |
|---|---|
| `local` | phép tính đã làm trong cùng đoạn thẳng thì chép lại; chỉ số đã kiểm với arena dài cố định thì không kiểm lại với arena dài ít nhất bằng vậy |
| `hoist` | phép tính không đổi trong vòng trong cùng được đưa ra trước vòng |
| `guard` | vòng đếm đọc ghi `a[v + i]` ở mọi lượt chỉ kiểm cả khoảng một lần trước vòng (lệnh IR `I_GUARD`) |
| `bases` | địa chỉ arena dùng trong vòng trong cùng được giữ ở thanh ghi (`I_RBASE`) |
| `rotate` | điều kiện thoát chuyển xuống cuối vòng |

Trong `x6/oemit` thêm hai phép chọn lệnh: tổng hai thanh ghi vào thanh ghi thứ ba là một `lea`; ghi hằng 32 bit vào arena `i64` không nạp hằng vào `rdx` trước.

`guard` chỉ áp dụng khi: vòng chỉ vào từ đầu và chỉ ra ở điều kiện đầu; biến đếm bắt đầu và kết thúc ở hằng, bước dương; truy cập chạy ở mọi lượt; không lệnh nào khác trong vòng có thể trap (chia, `@bound` còn lại, quét, đọc rộng); mọi arena bị ghi trong vòng có role plain. Khi đó kiểm tra trước vòng trap đúng khi một lượt nào đó sẽ trap, cùng mã 71. Các lệnh ghi mà vòng lẽ ra đã làm trước đó bị bỏ qua: trap kết thúc tiến trình và không ai bên ngoài thấy arena.

## 3. Số đo

Cùng máy (container x86_64, 4 CPU, GCC 14.2 cho cột C++, ftlc 0.5.0 build từ source), trung vị 25 lần, `examples/ftlc/run.py`; kết quả tính của mọi bản giống nhau.

| Module | g++ -O2 | g++ -O3 | ftlc | Rux trước | Rux sau | so với ftlc |
|---|---:|---:|---:|---:|---:|---|
| liveness | 35 ms | 32 ms | 34 ms | 56 ms | 42 ms | 1,65 lên 1,24 lần |
| intarith | 20 ms | 20 ms | 30 ms | 38 ms | 37 ms | 1,3 lần |
| sha256 | 666 ms | 302 ms | 325 ms | 369 ms | 359 ms | 1,1 lần |
| hasher | 76 ms | 75 ms | 65 ms | 115 ms | 105 ms | 1,6 lần |
| scan | 80 ms | 80 ms | 68 ms | 90 ms | 87 ms | 1,3 lần |

Lệnh máy thực thi của `liveness` (callgrind): 691 triệu xuống 328 triệu; bản g++ -O2 là 247 triệu.

Sau khi gộp `claude/perf-ftlc` tại `42be2e40` (chia cho hằng, chép và lấp cả vòng một lần, opcode syscall, region, SIMD) vào nhánh này, trung vị 31 lần: `liveness` 39 ms (ftlc 33 ms), `hasher` 93 ms (ftlc 72 ms). Các lượt đo trước đó cho `liveness` 37 đến 38 ms (ftlc 34 ms), tức khoảng 1,1 đến 1,2 lần.

Lưu ý khi gộp:

- `I_GUARD`, `I_RBASE` là 90, 91. `oemit::func` chỉ giao các lệnh đến `I_RET` cho `control`, nên `I_GUARD` được gọi riêng; thiếu dòng đó thì vòng lặp chạy không có kiểm tra biên.
- `length` và `bases` bỏ qua arena có bit trong `G_VARLEN`.
- `guard` chỉ nhận vòng gồm các lệnh có tên trong `quiet`; lệnh IR mới mặc định không được nhận.

## 4. Đã kiểm

Trên bản đã gộp `42be2e40`:

- `bootstrap.sh` (stage 2 == stage 3), `rul test rux/tests/rux` 859/0.
- 40 gate: `x64`, `vfy`, `asm`, `cli`, `jumps`, `depth`, `modules`, `docs`, `lines`, `rux_comments`, `rux_coverage`, `summary`, `rul_test`, `test_drop`, `verify`, `rewrite`, `dev`, `unverified`, `rlerr`, `run_cache`, `sort`, `join`, `reader`, `proof`, `proof_cache`, `slots`, `diag`, `ratchet`, `traps`, `derive`, `libs`, `bench`, `cli_rux`, `ruxc_src`, `m7`, `m8`, `crosskernel`, `ui`, `issue`, `employee_rules`.
- `tools/perf/fuzz_x64.py` có thêm vòng lặp trên một hàng của arena `i64`, một phần trap. So với bộ sinh mã không tối ưu (`--v12`, `--resize`, `--io`): không khác. Trên bản trước khi gộp, thử làm `guard` lỏng đi một phần tử thì fuzz bắt được.

Chưa chạy: `aarch64`, `windows`, `macos`, `tier0`, `arena`, `zig`, `editor`. Chưa làm mới seed.

## 5. Còn lại

- Vòng `live_out |= live_in` và vòng xóa: tự vector hóa (giai đoạn D của `perf-ftlc.md`). `guard` đã bỏ kiểm tra biên trong vòng, là điều kiện đầu cho bước này.
- Gộp lệnh đọc với phép toán (`or r, [mem]`).
