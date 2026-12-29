# Plan: Rux chạy ngang C/C++ trên cùng một thuật toán

Trạng thái (2026-12-28): chủ dự án chọn làm backend riêng trước; backend tối ưu đã viết và đo (mục 8), chưa merge. Mục 1 đến 7 là plan viết trước đó. Viết trên nhánh `claude/perf-ftlc`, tách từ `develop` tại `f67491b4`. Bổ sung cho `compiler-perf-safety.md` (N3): mục 3 của nó (đo) có một phần ở đây, mục 5 (làm nhanh) được thay bằng mục 5 dưới đây nếu chủ dự án đồng ý.

## 1. Cách đo

Năm module lấy từ [rysana-os/ftlc](https://github.com/rysana-os/ftlc) 0.5.0 (commit `cc98f0d`), viết lại bằng Rux trong `examples/ftlc/`. Bản C++ dùng thẳng header của FTLC (riêng `liveness` chép vòng lặp fixpoint ra mảng phẳng vì bản gốc nhận kiểu IR của FTLC). Mỗi cặp in ra cùng một giá trị băm; khác nhau là `run.py` dừng.

| Module | FTLC | Kiểm việc gì |
|---|---|---|
| `intarith` | `src/front/intarith.h` | số học có cờ tràn, chia không dấu |
| `sha256` | `src/support/sha256.h` | phép bit 32 bit, mảng nhỏ, gọi hàm nhỏ |
| `hasher` | `src/support/hash.h` | nhân 64 x 64 ra 128 bit, đọc 8 byte |
| `scan` | `src/support/scan.h` | quét byte bằng SSE2 |
| `liveness` | `src/backend/liveness.h` | bitset, worklist trên đồ thị |

Máy đo: container Linux x86_64, 4 CPU Xeon 2,1 GHz, GCC 14.2, Clang 18.1, FTLC build từ source bằng GCC 14. Đây là máy ảo dùng chung: số dao động cỡ 10%, chỉ nên đọc tỉ lệ.

```sh
sh rux/bootstrap.sh
python3 examples/ftlc/run.py FTLC_CHECKOUT --ftlc=PATH_TO_FTLC --ceiling --extra=develop=DIR_RUX_BUILD_CUA_DEVELOP
```

Cột Rux dựng bằng `rulc --dev` (bỏ bước chứng minh; mã sinh ra vẫn giữ mọi kiểm tra lúc chạy).

## 2. Kết quả

Thời gian chạy, trung vị 5 lần.

| Module | g++ -O2 | g++ -O3 | ftlc -O3 | Rux (develop) | Rux (bản thử) | IR→C | IR→C+b |
|---|---:|---:|---:|---:|---:|---:|---:|
| intarith | 27 ms | 22 ms | 33 ms | 126 ms | 106 ms | 31 ms | 22 ms |
| sha256 | 690 ms | 306 ms | 332 ms | 6719 ms | 5590 ms | 413 ms | 412 ms |
| hasher | 80 ms | 78 ms | 66 ms | 617 ms | 500 ms | 115 ms | 80 ms |
| scan | 74 ms | 75 ms | 65 ms | 1372 ms | 1074 ms | 263 ms | 79 ms |
| liveness | 32 ms | 29 ms | 31 ms | 163 ms | 141 ms | 38 ms | 40 ms |

- **Rux (bản thử):** `develop` cộng cấp phát thanh ghi trong `x64` (mục 4).
- **IR→C:** file `.rul` mà `rux` sinh ra, dịch từng node sang C (`tools/perf/rul2c.py`), giữ kiểm tra biên, trần vòng lặp, kiểm tra chia, rồi dịch bằng `clang -O2`. Nó trả lời: nếu backend tốt thì chương trình Rux này chạy bao nhiêu.
- **IR→C+b:** như trên, thêm những builtin mà Rux chưa có (`tools/perf/builtins_sim.py`): chia không dấu và nhân có cờ tràn cho `intarith`, nửa cao phép nhân và đọc 8 byte cho `hasher`, quét SSE2 cho `scan`.

So với bản C++ tốt nhất của mỗi dòng, `develop` chậm hơn 5,6 đến 22 lần. Số lệnh máy thực thi (callgrind) nhiều hơn g++ -O2: 16 lần (`intarith`), 9 lần (`liveness`), 24 lần (`hasher`).

## 3. Nguyên nhân

Xếp theo mức ảnh hưởng.

### 3.1 Backend `x64` không tối ưu (phần lớn khoảng cách)

Cùng IR, cùng kiểm tra lúc chạy, chỉ đổi backend: nhanh hơn 4 đến 16 lần (cột `develop` so với `IR→C`). Trong mã máy:

- Mỗi node `.rl` có một ô stack; nạp vào `rax`, `rcx`, tính, ghi lại. Vòng cộng `s = s + a[i]` mất 3,2 ns mỗi phần tử ở `develop` và 2,0 ns ở bản thử, so với 0,33 ns của C.
- So sánh rồi nhảy thành `cmp, setl, movzx, ghi, đọc, xor, ghi, đọc, test, je, jmp`.
- Hằng số nạp bằng `movabs` 10 byte rồi ghi ra stack.
- Đọc biến `var` là một node `LocalGet`, tức thêm một lần chép.
- Không inline, không gộp biểu thức chung, không đưa phép tính bất biến ra khỏi vòng lặp.

### 3.2 Gọi hàm đắt và không có inline

`rotr` trong `sha256` có 5 phép tính nhưng chạy khoảng 45 lệnh máy: prologue tăng và so `RT_DEPTH`, cộng và so `RT_UNITS` (bốn lần đọc-ghi bộ nhớ nối tiếp), hai guard stack, chép tham số. Một vòng lặp chỉ gọi hàm cộng hai số tốn 5,6 ns mỗi vòng, C không inline tốn 1,2 ns. Bằng chứng: chặn inline ở bản IR→C làm `sha256` chậm gấp đôi (779 ms lên 1612 ms, gcc -O2); tự inline bằng tay trong `.rux` giảm 6719 ms còn 4775 ms ngay trên `develop`.

### 3.3 Thiếu phép toán trong ngôn ngữ

| Thiếu | Hậu quả đo được |
|---|---|
| `u64`, chia và chia lấy dư không dấu | `intarith` phải chia từng bit, 64 vòng cho một phép chia |
| nửa cao của phép nhân, đọc 4 hay 8 byte, `bswap` | `hasher`: IR→C 115 ms, thêm builtin còn 80 ms (bằng C++) |
| vector hoặc builtin quét byte | `scan`: IR→C 263 ms, thêm SSE2 còn 79 ms (bằng C++) |
| cộng, trừ, nhân có cờ tràn | code port dài gấp 6 lần, phải chia ngược để kiểm tràn |
| mảng cục bộ, struct làm giá trị trả về | `sha256` phải để `w[64]`, `v[8]` trong region, có kiểm tra biên |
| `&&`, `\|\|` ngắn mạch | cả hai vế luôn chạy; lỗi dễ mắc: `j < end && f(j + 1)` vẫn gọi `f` khi `j == end` (chính tôi mắc khi viết bản thử) |
| xoay bit | chưa đo riêng; `rotr` viết bằng hai phép dịch và một phép hoặc |

### 3.4 Kiểm tra lúc chạy (nhỏ, trừ vài trường hợp)

Với backend tốt, kiểm tra biên, trần vòng lặp và kiểm tra chia tốn 0 đến khoảng 17% ở `intarith`, `hasher`, `scan`, `liveness`. Ở `sha256` bản viết tay, bỏ hết kiểm tra giảm 487 ms còn 377 ms (gcc -O3), vì kiểm tra chặn việc gộp 4 lần đọc byte thành một. `@bound(N)` ở backend hiện tại thêm khoảng 0,4 ns mỗi vòng (371 lên 446 ms cho 200 triệu vòng).

Kiểm tra biên hiện luôn được sinh ra, kể cả khi kernel đã chứng minh chỉ số trong biên. Bốn trong năm bản port (`sha256`, `hasher`, `scan`, `liveness`) không qua được `rulc` mặc định nếu không thêm guard hay invariant.

## 4. Thử nghiệm đã làm trong core

Commit `x64: prototype register allocation and store-to-load forwarding` trên nhánh này:

- `rux/x6/ra.rux`: mỗi hàm, 8 ô được dùng nhiều nhất (trọng số theo độ sâu vòng lặp) nằm trong `rbx`, `r8..r14`.
- Giá trị chỉ có một người dùng là node ngay sau thì không ghi ra stack; hằng số làm toán hạng thứ hai thành immediate.
- Hàm có node ngoài phần scalar và region (syscall, channel, ...) giữ mã cũ.

Kết quả: nhanh hơn 13 đến 22% trên năm module; vòng lặp đơn giản nhanh hơn 1,5 đến 1,8 lần (579 còn 371 ms). `rul test rux/tests/rux` 758/0; `check_x64` (fixpoint và 291 chương trình cho cùng kết quả), `check_vfy`, `check_asm`, `check_cli`, `check_jumps`, `check_depth`, `check_modules` đều qua. Chưa chạy các gate còn lại trong `rux-guide.md` và chưa làm mới seed.

Kết luận từ thử nghiệm: vá thêm vào backend một lượt sẽ không tới đích. Chi phí còn lại nằm ở lời gọi hàm, bản chép `LocalGet`, giá trị tạm sống qua nhiều node, so sánh rồi nhảy. Muốn xử lý chúng cần một IR có phân tích dòng dữ liệu. Vì vậy tôi đề xuất **không merge bản thử** như một bước riêng, trừ khi chủ dự án muốn có ngay mức tăng 13 đến 22% trước khi làm B2.

## 5. Plan

Đích đề xuất: mỗi module trong bộ đo chạy không quá 1,2 lần bản C++ tốt nhất (g++ -O3 hoặc ftlc). Đây là đích để đo, chưa phải cam kết: `ftlc` và GCC có vectorizer và nhiều pass mà Rux chưa có, riêng `sha256` IR→C vẫn còn 1,35 lần.

### Giai đoạn A: giữ bộ đo

| Bước | Việc | Gate |
|---|---|---|
| A1 | Đưa `examples/ftlc/run.py` vào CI, ghi bảng vào `doc/design/perf-baseline.md` | hai lần chạy chênh dưới 10% |
| A2 | Thêm module: lexer (`front/lexer_raw.cpp`), bảng băm (`support/containers.h`), cấp phát thanh ghi (`backend/regalloc.cpp`) | cùng đầu ra với bản C++ |
| A3 | Mỗi bước B, C ghi số trước và sau | bước không làm số tốt hơn thì không merge |

### Giai đoạn B: backend

| Bước | Việc | Vì sao, mức trông đợi | Gate |
|---|---|---|---|
| B1 (tùy chọn, quyết D1) | `rul build --release`: `.rl` đã verify sang C rồi `clang -O2`. `rul2c.py` là bản nháp; bản thật viết bằng Rux, phủ đủ opcode, giữ đúng mã trap | có ngay cột IR→C: còn 1,3 đến 4 lần bản C++ tốt nhất | cùng stdout và exit code với `x64` trên corpus của `check_x64` |
| B2 | Kế toán lời gọi: đồ thị gọi không có chu trình thì độ sâu và frame units tính lúc dịch, bỏ kiểm lúc chạy | prologue còn vài lệnh | `check_depth` |
| B3 | Middle-end mới giữa `.rl` và mã máy: dựng SSA (biến `var` thành giá trị), inline hàm nhỏ, gộp và truyền hằng, truyền bản chép | `sha256` khoảng 2 lần từ inline | fixpoint, `check_x64`, fuzz so Tier 0 với native |
| B4 | Cấp phát thanh ghi linear scan theo khoảng sống trên SSA, thay `ra.rux` | phần lớn khoảng cách 3.1 | như B3 |
| B5 | Chọn lệnh: so sánh gộp với nhảy, immediate, toán hạng bộ nhớ, `lea` | vòng lặp ngắn | như B3 |
| B6 | GVN, đưa phép bất biến ra khỏi vòng, bỏ kiểm tra biên khi khoảng giá trị hoặc nghĩa vụ đã chứng minh cho phép; `@bound` đếm trong thanh ghi hoặc bỏ khi đã chứng minh | `sha256` khoảng 20% | mỗi kiểm tra bị bỏ phải truy được về một chứng minh; fuzz |

B2 đến B6 nhắm tới mức của cột IR→C trừ đi khoảng cách giữa một backend nhỏ và clang. Tôi ước đoán (chưa đo) mức thực tế là 1,3 đến 2 lần clang.

### Giai đoạn C: ngôn ngữ

`.rl` v1 đóng băng, nên mỗi mục cần quyết: opcode mới ở bản phụ, hoặc builtin của `rux` hạ thành chuỗi node cũ mà backend nhận ra (quyết D3).

| Bước | Thêm | Đóng khoảng cách ở |
|---|---|---|
| C1 | `/u`, `%u`, `mulhi_u`, `rotl`, `rotr`, `bswap`, `popcnt`, `ctz` | `intarith`, `hasher`, `sha256` |
| C2 | `load_le32`, `load_le64`, `load_be32` và `store` tương ứng trên region `u8`, một lần kiểm biên | `hasher`, `sha256` |
| C3 | `add_ovf`, `sub_ovf`, `mul_ovf` | `intarith` |
| C4 | `find_byte`, `count_byte` (SSE2/AVX2/NEON), sau đó kiểu vector `u8x16`, `i64x4` dùng lại mã AVX2 của arena | `scan` |
| C5 | mảng cục bộ cố định (ở trên stack, có chứng minh biên), struct trả về, quá 4 tham số | `sha256`, độ dài code port |
| C6 | `&&`, `\|\|` ngắn mạch (đổi nghĩa: phải rà code cũ) hoặc thêm `and`, `or` | mọi chương trình |

### Giai đoạn D: khi số đo đòi

Tự vector hóa vòng lặp đơn giản; chuyển các pass sang `aarch64` và `wasm`.

## 6. Thứ tự

1. A1.
2. B1 nếu D1 đồng ý: kết quả sớm nhất, và là máy so sánh cho B3 đến B6.
3. C1 đến C3: nhỏ, độc lập với backend mới.
4. B2, B3, B4, B5, B6.
5. C4, C5, C6.

## 7. Quyết định cho chủ dự án

| Nr | Câu hỏi | Lựa chọn | Đề xuất |
|---|---|---|---|
| D1 | Có backend release qua C/clang không (trái nguyên tắc không LLVM) | (a) có, chỉ cho `--release`; (b) không, chỉ backend riêng | (a): đường ngắn nhất tới ngang C |
| D2 | Đích | 1,2 lần bản C++ tốt nhất, hoặc số khác | 1,2 lần với D1 (a); 2 lần nếu D1 (b) |
| D3 | Phép toán mới | (a) opcode mới ở `.rl` v1.x; (b) builtin hạ thành node cũ | (a) cho `load_le64`, `mulhi_u`, vector; (b) cho `rotl`, `popcnt` nếu backend nhận ra được |
| D4 | Bản thử cấp phát thanh ghi | (a) merge sau khi chạy đủ gate và làm mới seed; (b) bỏ, chờ B4 | (b) nếu làm B ngay |

## 8. Đã làm: backend tối ưu riêng

Bản thử ở mục 4 đã được thay bằng một backend đi qua IR trong `rux/x6/`:

| File | Việc | Bước trong plan |
|---|---|---|
| `oanal.rux` | chọn hàm nào tối ưu được; tính tĩnh độ sâu gọi và frame units, chỉ giữ kiểm tra lúc chạy khi cần; chọn hàm để inline | B2, B3 |
| `olow.rux` | đổi node `.rl` sang lệnh trên thanh ghi ảo, inline hàm tới 80 node | B3 |
| `oopt.rux` | gộp và truyền hằng, truyền bản chép, bỏ lệnh chết, gộp so sánh với nhảy, immediate | B3, B5 |
| `ora.rux` | tính khoảng sống, cấp phát linear scan trên 10 thanh ghi | B4 |
| `oemit.rux` | sinh mã máy; trap đặt ngoài đường chạy chính | B5 |

Node không có lệnh riêng (syscall, f64, lát cắt, grow, ...) vẫn do bộ sinh mã cũ viết, sau khi cất thanh ghi ra stack. Chương trình có channel, task, FFI hoặc vector, file PE của Windows và shared library vẫn dùng toàn bộ bộ sinh mã cũ. `aarch64` chưa đổi.

Số đo (cùng máy, trung vị 9 lần):

| Module | g++ -O2 | g++ -O3 | ftlc -O3 | Rux mới | Rux (develop) | IR→C | IR→C+b | Nhanh hơn develop |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| intarith | 21 ms | 21 ms | 30 ms | 52 ms | 125 ms | 32 ms | 22 ms | 2,4 lần |
| sha256 | 678 ms | 301 ms | 337 ms | 1199 ms | 6708 ms | 409 ms | 407 ms | 5,6 lần |
| hasher | 79 ms | 80 ms | 68 ms | 150 ms | 614 ms | 117 ms | 81 ms | 4,1 lần |
| scan | 75 ms | 77 ms | 66 ms | 360 ms | 1378 ms | 264 ms | 80 ms | 3,8 lần |
| liveness | 32 ms | 30 ms | 31 ms | 53 ms | 165 ms | 40 ms | 39 ms | 3,1 lần |

Đã kiểm: `bootstrap.sh` (stage 2 == stage 3), `rul test rux/tests/rux` 758/0, 23 gate (`check_x64`, `vfy`, `asm`, `cli`, `jumps`, `depth`, `modules`, `docs`, `lines`, `rux_comments`, `rux_coverage`, `summary`, `rul_test`, `test_drop`, `verify`, `rewrite`, `dev`, `unverified`, `rlerr`, `run_cache`, `sort`, `join`, `reader`), và 3000 chương trình ngẫu nhiên của `tools/perf/fuzz_x64.py` cho cùng stdout và exit code với backend cũ. Gộp thử với `claude/gpu-wgsl`: không xung đột, 759/0. Chưa chạy gate `aarch64`, `windows`, `proof`, `tier0`, `arena`, `zig`, `bench`; chưa làm mới seed.

Lỗi gặp khi viết, đều đã sửa: `&&` không ngắn mạch làm chỉ số âm (trap 71); gộp hằng dùng phép dịch logic cho phép dịch số học (ba test số nguyên có cỡ bắt được).

Còn lại so với đích "không thua ftlc": còn 1,7 đến 5,5 lần.

- `sha256` (3,6 lần ftlc): cần bỏ kiểm tra biên đã chứng minh, mở vòng lặp ngắn, đưa phần tử region vào thanh ghi (B6), và đọc 4 byte một lần (C2).
- `scan` (5,5 lần): mã vô hướng khó qua mức IR→C (264 ms); cần `find_byte`, `count_byte` hoặc kiểu vector (C4).
- `hasher` (2,2 lần): cần `mulhi_u`, `load_le64` (C1, C2).
- `intarith` (1,7 lần), `liveness` (1,7 lần): B6, và `/u`, `%u` cho `intarith` (C1).

## 9. Đã làm: chín lệnh mới (`.rl` 1.2)

| Lệnh | Trong Rux | Ý nghĩa |
|---|---|---|
| `MulHiU` | `mul_high_u(a, b)` | 64 bit cao của tích không dấu |
| `DivU`, `RemU` | `div_u(a, b)`, `rem_u(a, b)` | chia, dư không dấu; chia cho 0 thì trap 72 |
| `LoadLE32`, `LoadLE64`, `LoadBE32` | `load_le32(r, i)`, `load_le64(r, i)`, `load_be32(r, i)` | đọc 4 hoặc 8 byte của arena `u8` |
| `FindByte`, `CountByte` | `find_byte(r, from, to, c)`, `count_byte(r, from, to, c)` | tìm, đếm một byte; SSE2, 16 byte một bước |
| `FindByte3` | `find_byte3(r, from, to, set)` | byte đầu tiên bằng một trong ba byte ở 24 bit thấp của `set` |

Đọc hoặc quét ngoài arena thì trap 71. Proof kernel từ chối chương trình khi không chứng minh được khoảng đọc nằm trong arena hoặc số chia khác 0; `rulc --dev` để việc đó cho trap lúc chạy. Image dùng các lệnh này có minor version 2, image khác không đổi. Hàm do người dùng viết trùng tên vẫn được ưu tiên.

Số đo (cùng máy, trung vị 7 lần, `examples/ftlc/run.py`; kết quả tính của mọi bản giống bản C++):

| Module | g++ -O2 | g++ -O3 | ftlc | Rux (mục 8) | Rux (lệnh mới) | so với ftlc |
|---|---:|---:|---:|---:|---:|---:|
| intarith | 21 ms | 21 ms | 30 ms | 52 ms | 38 ms | 1,3 lần |
| sha256 | 674 ms | 303 ms | 337 ms | 1199 ms | 1195 ms | 3,5 lần |
| hasher | 76 ms | 75 ms | 65 ms | 150 ms | 116 ms | 1,8 lần |
| scan | 76 ms | 75 ms | 67 ms | 360 ms | 86 ms | 1,3 lần |
| liveness | 32 ms | 30 ms | 31 ms | 53 ms | 53 ms | 1,7 lần |

Phần lớn cải thiện của `scan` đến từ `find_byte3`, cùng loại hàm tìm ba byte bằng SIMD mà bản của ftlc dùng: bản thử với ba lượt `find_byte` nối nhau chỉ xuống được 174 ms.

Giới hạn:

- Chỉ x86_64. `aarch64`, `tier0`, `wasm` và decompile từ chối các lệnh này.
- Bộ đếm cost của verifier tính một lần quét là một bước, dù thời gian chạy tăng theo độ dài. Cần sửa trước khi dựa vào cost cho chương trình không tin cậy.
- `sha256` còn chậm nhất: cần bỏ kiểm tra biên đã chứng minh, mở vòng lặp ngắn và giữ phần tử region trong thanh ghi (B6).


Ngày 29/12 nhánh đã gộp `develop` (19d59d8a, từ khóa `region` đổi thành `arena`). Ô globals của backend tối ưu dời sang 80..91 để không trùng ô mới của `develop`, và chương trình có `ChanRecvRes`, `ChanTryRecvRes` dùng bộ sinh mã cũ như các chương trình channel khác. Đo lại sau khi gộp: intarith 38 ms (ftlc 29), sha256 1161 (323), hasher 116 (66), scan 86 (64), liveness 52 (29).

## 10. Đã làm: tối ưu `sha256`

| Thay đổi | Ở đâu | `sha256` sau bước này |
|---|---|---:|
| Trước khi làm | | 1161 ms |
| Cấp phát thanh ghi theo số lần dùng trên độ dài, không đuổi giá trị đang giữ thanh ghi: giá trị tạm không còn bị đẩy ra stack để nhường biến vòng lặp | `x6/ora.rux` | 1168 ms |
| `rotr32(x, n)` (`.rl` 1.2, `0x45`), dùng ở chỗ C++ gọi `std::rotr`; bảng `k` là arena `i64` như mảng `u32` của C++ | port, `x6` | khoảng 975 ms |
| Mở vòng lặp ngắn (tối đa 16 lượt); giữ phần tử của arena `i64` có độ dài cố định trong thanh ghi suốt vòng lặp | `x6/oloop.rux` | khoảng 445 ms |
| Bỏ kiểm tra biên và bộ đếm `@bound` trong vòng lặp đếm khi chúng không thể trap | `x6/oloop.rux` | khoảng 400 ms |

Cấp phát thanh ghi một mình không đổi `sha256` vì `v[8]` còn nằm trong bộ nhớ; bản viết `v` thành 8 biến cục bộ thì từ 901 ms còn 578 ms.

Điều kiện của hai phép biến đổi vòng lặp:

- Vòng lặp là một khối thẳng: không gọi hàm, không có node do bộ sinh mã cũ viết, mọi nhánh bên trong đều thoát ra cùng một chỗ.
- Arena được coi là có độ dài cố định khi `role` là plain, `min` bằng `max`, và chương trình không có node nào đổi độ dài arena.
- Trap trong vòng lặp kết thúc tiến trình, nên các lệnh ghi arena bị bỏ qua không ai thấy.

`tools/perf/fuzz_x64.py` có thêm các vòng lặp đếm và vòng lặp trên chỉ số hằng, một phần trong số đó trap.

Số đo sau cùng (cùng máy, trung vị 9 lần; kết quả tính giống bản C++):

| Module | g++ -O2 | g++ -O3 | ftlc | Rux | so với ftlc |
|---|---:|---:|---:|---:|---:|
| intarith | 21 ms | 21 ms | 30 ms | 39 ms | 1,3 lần |
| sha256 | 664 ms | 304 ms | 330 ms | 408 ms | 1,2 lần |
| hasher | 78 ms | 80 ms | 67 ms | 116 ms | 1,7 lần |
| scan | 75 ms | 75 ms | 66 ms | 90 ms | 1,4 lần |
| liveness | 33 ms | 30 ms | 31 ms | 52 ms | 1,7 lần |

## 11. Đã làm: tối ưu `hasher`

| Thay đổi | Ở đâu |
|---|---|
| `/` và `%` cho hằng số từ 2 trở lên thành phép dịch hoặc nhân lấy nửa cao, không còn `idiv` | `x6/oopt.rux`, `x6/oemit.rux` |
| Vòng lặp chỉ chép hoặc điền phần tử chạy một lần bằng chép khối, khi mọi truy cập nằm trong arena và không vượt `@bound`; nếu không thì vòng lặp chạy như cũ và trap đúng chỗ cũ | `x6/oloop.rux` |

`hasher` từ 116 ms còn 87 ms (ftlc 64 ms, chậm hơn 1,4 lần), trung vị 25 lần. Phần còn lại chủ yếu là `st` và `buf` nằm trong arena, trong khi C++ giữ cả đối tượng `Hasher` trong thanh ghi.

## 12. Đã gộp bảy nhánh song song

Ngày 29/12/2026. `claude/perf-ftlc` gồm `perf-op-sys`, `perf-op-memory`, `perf-op-simd`, `perf-liveness`, `perf-modules`, `perf-op-scalar` và `perf-op-control`. Mỗi nhánh có tài liệu riêng trong `doc/design/perf-*.md`. Chưa gộp vào `develop`.

Khi ghép phần số thực (`perf-op-scalar`) với phần luồng điều khiển (`perf-op-control`) có hai chỗ cho kết quả sai, đã sửa. Test `rux/tests/rux/x64_float_flow.rux` và `tools/perf/fuzz_float.py` giữ hai chỗ này.

| Lỗi | Sửa |
|---|---|
| Nhánh `if` so sánh hai `f64` bị đổi thành phép chọn so sánh số nguyên | `x6/oflow` giữ nguyên nhánh đó |
| Gọi qua bảng hàm không cất các thanh ghi xmm còn dùng | `x6/oemit`, `x6/ocall` cất như lời gọi thường |

### Số đo trên bản đã gộp

Trung vị 15 lần, máy ảo 4 CPU Xeon 2,6 GHz, cột C++ dùng `g++ -O2`. Số đo trên máy này không so trực tiếp với các mục trước, vì máy đo đã đổi: cùng một commit cho `interp` 234 ms trên máy trước và 339 ms trên máy này.

| Module | g++ -O2 | ftlc | Rux | Rux / ftlc |
|---|---:|---:|---:|---:|
| intarith | 20 ms | 28 ms | 24 ms | 0,9 |
| liveness | 34 ms | 35 ms | 37 ms | 1,1 |
| sha256 | 639 ms | 341 ms | 394 ms | 1,2 |
| regalloc | 130 ms | 123 ms | 148 ms | 1,2 |
| scan | 71 ms | 66 ms | 86 ms | 1,3 |
| lvn | 115 ms | 127 ms | 168 ms | 1,3 |
| hashmap | 148 ms | 148 ms | 199 ms | 1,3 |
| domtree | 89 ms | 85 ms | 115 ms | 1,4 |
| hasher | 79 ms | 69 ms | 104 ms | 1,5 |
| lexer | 104 ms | 94 ms | 162 ms | 1,7 |
| interp | 152 ms | 159 ms | 330 ms | 2,1 |

### Còn lại

- `interp`: kiểm tra ngăn xếp, cất và nạp thanh ghi quanh lời gọi, nạp địa chỉ arena.
- `lexer`: không có phép phân loại 16 byte một lần, một `var` nằm một chỗ suốt đời.
- `hasher` và `hashmap` chậm hơn khoảng 5-10% so với lúc mới gộp `perf-modules`, dù số lệnh máy chạy gần như không đổi. Đã thử căn đầu vòng lặp theo 32 byte, không nhanh hơn.
- Lỗi có sẵn, chưa sửa: gọi qua bảng hàm bốn tham số, đối số đầu là biến, thì biên dịch bị từ chối; `cap auto` không cấp quyền ghi cho `sys_open_at`; `-x` với `f64` 0.0 cho `+0.0`.
- Chưa chạy: gate cần Lean hoặc VS Code, gate `aarch64`, `windows`, `macos`, `zig`.

## 13. `lexer` và `interp`

Ngày 29/12/2026. Ba thay đổi ở backend x86_64:

| Thay đổi | Ở đâu |
|---|---|
| Một giá trị chỉ giữ thanh ghi ở những đoạn còn cần nó, không phải từ lần dùng đầu đến lần dùng cuối | `x6/ora` |
| Giá trị dùng nhiều đang nằm trên stack được lấy lại thanh ghi của các giá trị dùng ít hơn | `x6/oevict` |
| `if a && b`, `if a \|\| b` thành một nhánh cho mỗi phép so sánh, vẫn tính cả hai vế trước nên trap không đổi | `x6/obool` |

877 test, 36 gate và các test ngẫu nhiên không lệch.

| Module | ftlc | Rux | Rux / ftlc |
|---|---:|---:|---:|
| intarith | 28 ms | 22 ms | 0,8 |
| liveness | 36 ms | 39 ms | 1,1 |
| sha256 | 341 ms | 395 ms | 1,2 |
| hashmap | 150 ms | 180 ms | 1,2 |
| regalloc | 126 ms | 155 ms | 1,2 |
| lexer | 96 ms | 118 ms | 1,2 |
| scan | 69 ms | 89 ms | 1,3 |
| lvn | 128 ms | 166 ms | 1,3 |
| domtree | 86 ms | 113 ms | 1,3 |
| hasher | 69 ms | 96 ms | 1,4 |
| interp | 161 ms | 311 ms | 1,9 |

### `interp` còn chậm vì đâu

- Rux chạy 3,2 tỉ lệnh máy, bản C++ (`g++ -O2`) 1,7 tỉ.
- Thử bỏ hết kiểm tra biên và kiểm tra độ sâu lời gọi: 309 ms còn 268 ms (13%). Phần còn lại là chất lượng mã: nạp địa chỉ arena, chép thanh ghi, lời gọi hàm.
- Đã thử tăng ngưỡng inline: không nhanh hơn, không giữ.
- Muốn giảm tiếp phải sửa sâu hơn: giữ địa chỉ arena trong thanh ghi suốt hàm và cách truyền đối số, giá trị trả về.

## 14. Lời gọi hàm

| Thay đổi | Ở đâu |
|---|---|
| Đối số (và hai tham số đầu) mà không lời gọi nào chạy trong lúc nó còn sống thì được xếp ngay vào thanh ghi truyền (`rdi`, `rsi`) | `x6/ora` |
| Kết quả được trả về ngay sau khi tính thì nằm luôn trong `rax` | `x6/oemit` |

Đo bằng số chu kỳ, ghim một nhân hiệu năng (`taskset`), lấy nhỏ nhất của 40 lần:

| Module | Lệnh máy trước | Lệnh máy sau | Chu kỳ trước | Chu kỳ sau | Chu kỳ ftlc |
|---|---:|---:|---:|---:|---:|
| interp | 3,21 tỉ | 3,10 tỉ | 787 triệu | 788 triệu | 446 triệu |
| lvn | 1,30 tỉ | 1,29 tỉ | 467 triệu | 465 triệu | 380 triệu |
| domtree | 0,54 tỉ | 0,54 tỉ | 328 triệu | 329 triệu | 274 triệu |

Hai thay đổi này bớt lệnh và làm mã ngắn hơn, nhưng **không nhanh hơn**: CPU đổi tên thanh ghi nên các lệnh chép bị bớt gần như không tốn gì.

Đã thử, không nhanh hơn, không giữ: kiểm tra ngăn xếp bằng `add [mem]` rồi `test byte [mem]` (bớt 3% lệnh, chu kỳ như cũ); tăng ngưỡng inline đến 300 node (chu kỳ như cũ).

Vá thử ảnh để bỏ việc ghi bộ đếm ngăn xếp chỉ được khoảng 5%. `lvn` và `domtree` gần như không tốn gì cho lời gọi (dưới 2% số lệnh).

Máy đo có hai loại nhân: cùng một chương trình chạy trên nhân tiết kiệm điện chậm gấp đôi. Khi so hai bản, phải ghim nhân.

## 15. Chép khối, `mul_high_u`, hằng số trên stack

| Thay đổi | Ở đâu |
|---|---|
| Chép và điền khối tính số phần tử, đích và nguồn vào `rcx`, `rdx`, `rax` khi `rsi`, `rdi` còn giữ giá trị; chỉ cất `rsi`, `rdi` khi giá trị trong đó còn cần sau lệnh (trước đây luôn `push`, `pop`) | `x6/oemit` |
| `mul_high_u` là một lệnh `mul` với toán hạng thứ hai đọc tại chỗ, kết quả lấy từ `rdx` | `x6/oemit` |
| Hằng số không được thanh ghi và tạo trong vòng lặp được ghi vào ô stack một lần khi vào hàm; hằng khác trên stack ghi thẳng, không qua `rax` | `x6/oevict`, `x6/oemit` |

Số đo bằng `perf stat`, ghim một nhân hiệu năng, lấy lượt ít chu kỳ nhất trong 25 lượt (Intel i7-1355U):

| Module | Lệnh máy trước | Lệnh máy sau | Chu kỳ trước | Chu kỳ sau | Chu kỳ ftlc |
|---|---:|---:|---:|---:|---:|
| hasher | 675 triệu | 626 triệu | 259 triệu | 253 triệu | 207 triệu |
| lexer | 667 triệu | 637 triệu | 337 triệu | 333 triệu | 279 triệu |

Các module khác gần như không đổi số lệnh máy. Chu kỳ của `liveness` xê dịch 2-4% khi mã trước nó ngắn đi vài byte (vòng lặp trong chỉ 8 lệnh, nhạy với vị trí mã). Bớt lệnh ở đây gần như không làm nhanh hơn: phần bị bớt không nằm trên chuỗi phụ thuộc dài nhất.

## 15. `interp`: chép hàm nằm trên vòng gọi

Đo theo chu kỳ cho thấy `interp` không chậm vì cache (gần như mọi lần đọc trúng L1, không có lỗi chuyển tiếp store sang load, sai nhánh bằng bản C++) mà vì chuỗi phụ thuộc và số lời gọi: bản Rux gọi hàm 65 triệu lần, `ftlc` 37 triệu lần. Trong đó `operand` và `binary` nằm trên vòng gọi `eval` → `binary` → `operand` → `eval`, nên trước đây không bao giờ được chép vào nơi gọi, dù tăng ngưỡng inline.

| Thay đổi | Ở đâu |
|---|---|
| Hàm trên vòng gọi cũng được chép, miễn mỗi vòng còn giữ một hàm được gọi thật (bản chép không chứa lại chính nó) và mọi bản chép vẫn trong ngưỡng cũ. Số frame và đơn vị frame vẫn đếm như khi còn gọi, nên trap 78 và 70 xảy ra đúng chỗ cũ | `x6/oanal` |

Trên cùng máy, ghim một nhân hiệu năng, nhỏ nhất của 20 đến 30 lần: từ 775 còn 728 triệu chu kỳ (`ftlc` 440 triệu), lệnh máy từ 2,89 còn 2,71 tỉ. Bản thử bỏ hết kiểm tra lúc chạy: từ 677 còn 602 triệu chu kỳ.

Đã thử, không giữ: nâng ngưỡng inline lên 200 node và 4000 node cho mọi bản chép (khi còn kiểm tra: nhanh thêm khoảng 4%; khi bỏ kiểm tra: khoảng 1,5%; trình biên dịch to thêm 40%).

Với kiểm tra còn bật, phần "chờ backend" gần như hoàn toàn do ô đếm ngăn xếp: mỗi lời gọi đọc rồi ghi cùng một ô nhớ lúc vào và lúc ra.

## Kiểm tra lúc chạy đã bỏ (29/12/2026)

Theo quyết định của chủ dự án, mã x86-64 không còn kiểm tra an toàn lúc chạy (chỉ số, độ dài vùng nhớ, độ sâu lời gọi, stack, giới hạn vòng lặp, bảng hàm), dù chương trình đã được chứng minh hay chưa. `x64 --checks` giữ lại các kiểm tra để so sánh. Lỗi mà phần chứng minh không bắt được sẽ đọc hoặc ghi sai bộ nhớ.

## Lời gọi ở vị trí cuối thành lệnh nhảy

Khi sau lời gọi chỉ còn các lệnh chép, nhảy và `return` chính kết quả đó, backend viết `leave; jmp` thay cho `call; leave; ret` (`jmp rax` với lời gọi qua bảng hàm). Điều kiện: phần kết hàm không phải trừ ô đếm ngăn xếp và không khôi phục `@depth(N)` (`x6/ocall::tails`).

`interp`, ghim một nhân hiệu năng, ít chu kỳ nhất trong 30 lần: 577 còn 509 triệu chu kỳ (`ftlc` 446 triệu), số lời gọi từ 47 còn 26 triệu (`ftlc` 37 triệu), lệnh máy từ 1,76 còn 1,72 tỉ. Các module khác không đổi số lệnh máy.

Đã thử, không giữ (chu kỳ không đổi hoặc trong nhiễu khoảng 3%): nâng `COPIES` lên 1200, 2000, 4000 để chép `wrap`; căn đầu hàm 16, 32, 64 byte; thay lệnh nhảy đến `return` bằng chính `return`; bỏ khung hàm khi hàm chỉ có lời gọi cuối.

## Vòng lặp từng phần tử chạy bằng SSE2, đọc rộng ở địa chỉ tĩnh (29/12/2026)

| Thay đổi | Ở đâu |
|---|---|
| `load_le32`, `load_le64`, `load_be32` của arena độ dài cố định đọc thẳng ở địa chỉ của arena, không nạp địa chỉ từ `r15` trước | `x6/oemit` |
| Vòng `d[i + p] = d[i + p] op s[i + q]` (`op` là `+ - & \| ^`, hai arena 8 byte khác nhau) chạy 4 phần tử một bước bằng SSE2, phần dư từng phần tử. Với `--checks`, đoạn vượt arena vẫn chạy vòng cũ và trap đúng chỗ. Vị trí bù tính trong vòng từ giá trị không đổi (`x * W`) được đưa ra trước vòng, cả cho vòng chép | `x6/oloop`, `x6/intrin` |

Đo ghim một nhân hiệu năng, nhỏ nhất của 40 lần chạy:

| Module | ftlc | Rux trước | Rux sau | Lệnh máy trước → sau | Chu kỳ trước → sau |
|---|---:|---:|---:|---:|---:|
| liveness | 24,2 ms | 26,7 ms | 23,5 ms | 284 → 225 triệu | 106 → 92 triệu |

Các module khác không đổi quá nhiễu đo.

Đã thử, không giữ:

- `scan`: nạp ba thanh ghi kim của `find_byte3` từ hằng số thay cho dãy `pshufd` mỗi lần gọi. Bớt 10 triệu lệnh máy, chu kỳ không giảm. Một số đo lẻ cho thấy giảm 10% không lặp lại được.
- `lexer`: đổi chuỗi `if` theo lớp ký tự thành `switch` trong bản chuyển: số lần sai nhánh và chu kỳ như cũ.
- `lexer`: tính độ dài tên không rẽ nhánh trong bản chuyển (FTLC dùng SSE2 ở đó): bớt 0,6 triệu lần sai nhánh, thêm 100 triệu lệnh máy, chu kỳ chỉ giảm 1%.

## Tách khoảng sống ở vòng lặp (29/12/2026)

| Thay đổi | Ở đâu |
|---|---|
| Sau lần cấp thanh ghi đầu, giá trị phải nằm trên stack mà một vòng lặp không gọi hàm có đọc hoặc ghi được một bản riêng cho vòng đó: chép vào trước vòng, ghi ngược sau mỗi lần gán nếu còn đọc sau vòng. Cấp thanh ghi lại; cặp nào cả hai bên đều không được thanh ghi thì nhập lại như cũ. Chỉ áp dụng cho vòng ngoài cùng không có lời gọi, không có node của bộ sinh mã cũ, chỉ vào từ đầu vòng | `x6/osplit` |

Đo bằng `perf stat`, ghim một nhân hiệu năng, ít chu kỳ nhất trong 20 lần:

| Module | Chu kỳ trước | Chu kỳ sau | Chu kỳ ftlc |
|---|---:|---:|---:|
| hasher | 231 triệu | 222 triệu | 207 triệu |
| hashmap | 452 triệu | 440 triệu | 439 triệu |
| regalloc | 407 triệu | 404 triệu | 375 triệu |
| lexer | 336 triệu | 337 triệu | 279 triệu |
| lvn | 429 triệu | 426 triệu | 379 triệu |
| interp | 511 triệu | 512 triệu | 444 triệu |

Mức tăng nhỏ: CPU đo (Raptor Lake) chuyển tiếp ghi rồi đọc trên stack gần như miễn phí, nên bỏ được ghi-đọc trong vòng lặp không bớt nhiều chu kỳ.

Phần chênh còn lại, theo bộ đếm của CPU:

- `interp`: số lệnh và số lần sai nhánh gần bằng bản của ftlc, chênh nằm ở phía nạp lệnh (front-end), tức cách xếp mã.
- `lvn`: chênh nằm ở số micro-op phải chạy (nhiều hơn khoảng 30%), rải trên nhiều chỗ.
- `lexer`: sai nhánh nhiều hơn (6,3 so với 4,5 triệu); ftlc phân lớp ký tự bằng bảng nhảy, bản Rux là chuỗi `if`.

Đã thử, không giữ: thêm lượt tách thứ hai ở vòng lặp trong cùng (chu kỳ không đổi).

## Xếp mã: đường lạnh ra cuối hàm, xoay vòng lặp (30/12/2026)

| Thay đổi | Ở đâu |
|---|---|
| `if c { ...; return k }` không gọi hàm nào được coi là không chạy: thân chuyển ra cuối hàm, nhánh trước nó đảo lại, đường đi tiếp chạy thẳng | `x6/olayout::layout` |
| Đầu vòng lặp chỉ gồm một nhánh thì lệnh nhảy ngược ở cuối vòng thành nhánh đảo về thân vòng | `x6/olayout::rotate` |

`interp`: số nhánh được nhảy từ 228 còn 195 triệu (`ftlc` 196 triệu). Chu kỳ phụ thuộc mạnh vào vị trí mã (từ 514 đến 581 triệu khi chỉ thêm một hàm phía trước), nên đo ở sáu độ dịch mã: trung bình 547 còn 505 triệu. Gần hết phần này do đường lạnh. Xoay vòng cho `sha256`, `hashmap` và `domtree` thêm 1-2%.

Đã thử, không giữ: chuyển cả thân kết thúc bằng lệnh nhảy (`return` của hàm đã được chép vào) thì `hasher` chậm 9% và `lvn` chạy thêm 4% số nhánh, vì nhiều thân như vậy chạy thường xuyên.

`lexer` vẫn sai nhánh nhiều hơn (6,3 so với 4,6 triệu). Đo từng lệnh: chuỗi `if` theo lớp ký tự sai khoảng 2,5 triệu lần, bảng nhảy của `ftlc` 2,2 triệu; nhánh khoảng trắng hai bên như nhau; nhánh SWAR tính độ dài tên trong bản chuyển sai khoảng 0,55 triệu lần, phần còn lại rải ở nhiều nhánh nhỏ. Hai thay đổi trên không đổi số này.
