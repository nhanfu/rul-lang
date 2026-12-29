# Kế hoạch: dùng rux-anything viết lại vài dự án mã nguồn mở (sqlite) để kiểm chứng Rux, chạy nhiều agent trên máy Linux

Trạng thái: PLANNED (2026-12-28). Mục N4 của `doc/design/master-plan.md`. Chưa có agent nào được khởi động. Viết trên `develop` tại `2b9af35`.

Yêu cầu của chủ dự án: dùng rux-anything để viết lại một số dự án mã nguồn mở nổi tiếng, ví dụ sqlite, để kiểm chứng performance của Rux sau khi refactor; spawn nhiều agent local Linux để làm.

## 1. Chọn dự án

| Dự án | Ngôn ngữ, cỡ (cần đo lại) | Test và benchmark công khai | Vì sao | Vai trò |
|---|---|---|---|---|
| zlib (hoặc lz4) | C, nhỏ | output so được từng byte; zlib có test riêng | hàm thuần trên buffer, không cấp phát phức tạp; là pilot rẻ cho skill (B3 của `rux-anything.md`) | pilot |
| sqlite | C, bản gộp `sqlite3.c` khoảng 250 nghìn dòng | bộ test TCL công khai, `sqllogictest`, benchmark `test/speedtest1.c`; bộ TH3 **không** công khai | yêu cầu của chủ dự án; có cả code nóng thuần (so bản ghi, varint, so khớp LIKE, sort) lẫn code khó (cây B, cache trang, VFS, máy ảo VDBE) | mục tiêu chính |
| jq hoặc một công cụ dòng lệnh C khác | C | test của dự án | Blood đưa ra số so với jq, ripgrep, zlib; có thì so được trên trang N1 | sau, tuỳ chọn |

Giấy phép: sqlite là public domain, zlib theo giấy phép zlib; bản viết lại giữ ghi chú nguồn và giấy phép gốc.

## 2. sqlite: làm từng phần, không viết lại cả một lần

Theo vòng của `rux-anything` (A0 đến A9): profile thật trước, rồi mới chọn.

1. Workload: `speedtest1` (đủ các nhóm: insert, select theo chỉ số, sort, join, update), cộng một workload đọc nhiều chọn cùng chủ dự án. Đo trên bản sqlite gốc, version ghim bằng hash.
2. Ứng viên điểm nóng **cần profile xác nhận** (đoán từ cấu trúc của sqlite, chưa đo): so sánh bản ghi (`sqlite3VdbeRecordCompare` và giải nén bản ghi), đọc ghi varint, phân tích ô của cây B, so khớp `LIKE`/`GLOB`, đổi UTF-8/UTF-16, sort ngoài (`vdbesort.c`), hàm băm của cache trang.
3. Cái gì để lại (`keep`) ít nhất lúc đầu: vòng lặp chính của VDBE (một `switch` rất lớn trên con trỏ), VFS và khoá file, cấp phát bộ nhớ của sqlite (Rux không có heap tự do), các callback do người dùng đăng ký (Rux không lưu callback).
4. Ranh giới: hàm C của sqlite được thay bằng hàm `@c_export` của Rux trong một `.so` (hoặc nối tĩnh), có tham số buffer: **cần B2 của `rux-anything.md`**. Qua process thì quá chậm cho hàm gọi hàng triệu lần.
5. Cuối cùng, nếu các phần nóng đã xong và chủ dự án muốn: Rux giữ điểm vào (`rxa app`), phần còn lại port tiếp hoặc giữ C.

Gate của mỗi unit sqlite (thêm vào gate chung ở mục 4 của `rux-anything.md`):
- bộ test TCL của sqlite có chạm tới unit đó, và `sqllogictest`, cho cùng kết quả với unit bật;
- `speedtest1` toàn bộ không chậm hơn bản gốc; thời gian của riêng unit (qua `rul prof` của N3 A3) ghi lại;
- code Rux build bằng `rulc` mặc định (đã chứng minh);
- fuzz input của unit (ví dụ bản ghi hỏng, varint dài) không làm trap; dữ liệu hỏng trả lỗi như sqlite gốc trả `SQLITE_CORRUPT`.

Điều được kiểm chứng ở cuối: (1) tốc độ của Rux sau N3 trên code thật, không phải kernel tự viết; (2) code thật viết được trong giới hạn của Rux (region, không callback); (3) chứng minh lúc compile bắt được lỗi trên dữ liệu hỏng mà C chỉ kiểm lúc chạy.

## 3. Nhiều agent trên máy Linux của chủ dự án

Chỉ là kế hoạch; không agent nào được khởi động khi chưa có chủ dự án đồng ý.

**Bố cục trên đĩa.**
- Một clone của `rul-lang` và một clone của dự án đích (sqlite, ghim version), ví dụ trong `~/rux-oss/`.
- Mỗi unit một worktree: `git worktree add ../wt/<unit> -b oss/sqlite/<unit>` từ nhánh tích hợp `oss/sqlite`. Mỗi agent chỉ sửa worktree của mình.
- Nhánh tích hợp `oss/sqlite` chỉ do một agent điều phối merge vào, sau khi gate của unit qua. Không agent nào push lên `develop`; chủ dự án merge khi xem xong (theo cách làm hiện nay).

**Vai trò.**
| Agent | Làm gì |
|---|---|
| điều phối (1) | chạy A0 đến A2 (profile, analyze), giữ bảng `oss/sqlite/units.md` (unit, agent, trạng thái, số đo), chia unit, chạy gate cuối, merge vào `oss/sqlite` |
| port (N) | mỗi agent một unit: A3 đến A8 trong worktree của nó, báo kết quả bằng commit và một dòng trong file báo cáo của unit, không sửa `units.md` |
| compiler (0 hoặc 1) | khi một unit bị chặn vì thiếu tính năng của Rux (ví dụ B2), ghi thành issue trong `rul-lang` thay vì lách trong code port |

**Chạy như thế nào.** Claude Code chạy không giao diện (`claude -p` với prompt là skill `rux-anything` và thẻ của unit), hoặc mỗi agent một khung `tmux`; một script `tools/oss/spawn.sh` tạo worktree và khởi động agent, `tools/oss/status.sh` đọc trạng thái. Số agent port: khoảng nửa số nhân CPU, trừ các nhân dành cho đo (D-O2).

**Tránh đo sai khi nhiều agent cùng chạy.**
- Gate về đúng (test, diff, chứng minh) chạy song song thoải mái.
- Gate về tốc độ chạy tuần tự qua một khoá (`flock /tmp/rux-bench.lock`), trên các nhân dành riêng (`taskset`), khi không agent nào khác đang build nặng trên các nhân đó; số công bố chỉ lấy từ các lần chạy này.
- Giới hạn tài nguyên mỗi agent (`systemd-run --scope -p MemoryMax=... -p CPUQuota=...` hoặc `ulimit`) để một build không làm chậm cả máy.

**An toàn.** Agent chỉ làm trong thư mục `~/rux-oss/`; không có quyền push lên `develop` hay `main`; record (A4) chạy trên bản sao dữ liệu thử, không trên dữ liệu thật (như `rust-anything` khuyên).

## 4. Các bước

| Bước | Việc | Gate | Phụ thuộc |
|---|---|---|---|
| O1 | Pilot zlib (hoặc lz4) với 1 agent | 3 unit nóng nhất qua gate; số đo trước và sau | N2 B1, B2; N3 A |
| O2 | Dựng script nhiều agent (`spawn.sh`, `status.sh`, khoá đo), thử với 2 agent trên pilot | hai unit song song, không đụng nhau, số đo ổn định | O1 |
| O3 | sqlite: profile `speedtest1`, chia unit, bảng `units.md` | danh sách unit có số % thời gian | O2 |
| O4 | sqlite: port song song các unit `ready` | mỗi unit qua gate mục 2 | O3; N3 C2 (cấp phát thanh ghi) để số tốc độ có ý nghĩa |
| O5 | Báo cáo: tốc độ, số dòng, số nghĩa vụ chứng minh, lỗi tìm thấy; đưa lên trang (N1 S9, S11) khi chủ dự án đồng ý | | O4 |

## 5. Thư viện C/C++ nổi tiếng để chứng minh tốc độ (bổ sung 2026-12-28)

Chủ dự án muốn, sau các backend, viết lại các thư viện C/C++ nổi tiếng để xem Rux có thật sự ấn tượng về tốc độ. Tiêu chí chọn: có bản C/C++ đã tối ưu rất kỹ (so được), có test hoặc vector kiểm tra chính thức, có benchmark chuẩn mà cộng đồng đã dùng, giấy phép cho phép, và đi qua được giới hạn của Rux (arena có `max`, không callback lưu lại). Cách làm vẫn là rux-anything: từng hàm nóng, qua C ABI, có gate.

| Thư viện | Phần viết lại | Kiểm đúng | Benchmark | Rux cho thấy gì | Giấy phép (cần kiểm lại) |
|---|---|---|---|---|---|
| xxHash, BLAKE3 | toàn bộ hàm băm | vector kiểm tra chính thức; output giống từng byte | công cụ bench của từng dự án | lane `u32`, `u64` (N7); BLAKE3 có bản SIMD viết tay để so | BSD-2; CC0 hoặc Apache-2.0 |
| zstd (cùng zlib, lz4 đã có) | giải nén trước, rồi nén | giải nén giống từng byte; nén cùng mức cho cùng byte với cùng phiên bản; bộ test và fuzz của zstd | `zstd -b`, lzbench, Silesia corpus | code nhánh nhiều, đọc dữ liệu hỏng mà chứng minh không đọc ngoài buffer | BSD hoặc GPLv2 |
| simdjson | phân tích JSON | JSONTestSuite (bộ ca đúng và sai), output thu gọn giống từng byte | các file chuẩn của simdjson (ví dụ twitter.json), GB/s | lane `u8x64` và mask (N7); điểm mạnh nhất của SIMD | Apache-2.0 hoặc MIT |
| libpng, libjpeg-turbo | giải mã (inflate và lọc của PNG; IDCT, đổi màu của JPEG) | PngSuite; bộ test của libjpeg-turbo (so checksum ảnh); giải mã giống từng byte với cùng phương pháp IDCT | `tjbench` của libjpeg-turbo, thời gian giải mã một bộ ảnh | dữ liệu từ ngoài (ảnh hỏng) không làm crash | libpng; IJG và BSD |
| RE2 (đề xuất hơn PCRE2) | DFA và phần khớp | bộ test của RE2; so kết quả khớp | bộ benchmark regex `rebar` | RE2 chạy thời gian tuyến tính, không quay lui, hợp với vòng lặp có `@bound`; PCRE2 quay lui khó chứng minh kết thúc | BSD-3 |
| GEMM kiểu BLIS / OpenBLAS | nhân ma trận `f32`, `f64` | so với BLAS tham chiếu trong sai số | GFLOPS theo cỡ ma trận | lane `f32`/`f64`, rồi cùng code trên GPU (phép khối ma trận, `gpu-backends.md` mục 9) so với cuBLAS | BSD-3 |
| FFT (pocketfft hoặc KissFFT; FFTW là GPL) | FFT 1 chiều và 2 chiều | so với DFT trực tiếp trong sai số | benchFFT | lane và cách sắp xếp dữ liệu | BSD; FFTW GPL nên chỉ so tốc độ, không chép code |
| ggml (lõi của llama.cpp) | các kernel: nhân ma trận lượng tử (q4, q8), softmax, rmsnorm, rope | logits so với ggml trong sai số; perplexity trên cùng tập văn bản | `llama-bench` (token mỗi giây) | **sân chơi chính cho nhiều backend**: ggml có sẵn backend CPU SIMD, CUDA, Metal, Vulkan, nên so từng backend của Rux với backend tương ứng của ggml | MIT |
| sqlite | như mục 2 | như mục 2 | `speedtest1` | code thật lớn | public domain |
| GEMM kiểu CUTLASS (NVIDIA) | nhân ma trận trên tensor core: `bf16`, `fp8`, `i8` với cộng dồn rộng | so với BLAS tham chiếu trong sai số | **TFLOPS so với đỉnh lý thuyết của GPU và so với cuBLAS** | đơn vị ma trận và kiểu hẹp (`gpu-types.md` mục 10); số đỉnh, không phải số "chạy được" | BSD-3 |
| FlashAttention (FA2, FA3) | kernel attention gộp (một lần đọc Q, K, V, softmax trực tuyến) | so với attention viết thẳng (tính đủ ma trận) trong sai số | TFLOPS so với bản tham chiếu của FlashAttention và so với đỉnh của GPU | bộ nhớ `on workgroup`, rào, `mma`: thứ khó viết nhất trên GPU, có chứng minh không ghi chồng | BSD-3 |
| Marlin hoặc kernel tương tự | nhân ma trận trọng số `i4` với đầu vào `f16`/`bf16` | so với đổi kiểu rồi nhân thường | token mỗi giây khi chạy mô hình lượng tử | `i4` để lưu, đổi kiểu ngay trong kernel | Apache-2.0, cần kiểm |

**Về llama.cpp (ggml) và các bộ chạy mô hình nhanh hơn.** llama.cpp ưu tiên chạy được ở mọi nơi (CPU, Apple, Vulkan, CUDA), nên trên GPU NVIDIA dòng datacenter nó thường chậm hơn các bộ chạy chuyên dụng như vLLM, TensorRT-LLM, SGLang. Nhưng các bộ đó phần lớn là Python và việc xếp lịch cho nhiều yêu cầu cùng lúc (batching), còn tốc độ nằm ở **các kernel** chúng dùng: FlashAttention, GEMM kiểu CUTLASS, kernel `i4` kiểu Marlin. Nên so sánh công bằng là so **kernel với kernel**, không viết lại cả bộ chạy. Đề xuất giữ hai loại mục tiêu: ggml cho độ phủ nhiều backend (so từng backend của Rux với backend tương ứng của ggml), và CUTLASS GEMM, FlashAttention, Marlin cho tốc độ đỉnh (đo TFLOPS so với đỉnh lý thuyết và so với thư viện của hãng). Hai loại sau cần GPU NVIDIA thật, thuê cloud thì chủ dự án duyệt từng lần (D-G9).

**Thứ tự đề xuất:** xxHash và BLAKE3 (nhỏ, so từng byte, đo ngay được lane mới), zstd, simdjson, libpng và libjpeg-turbo, GEMM, FFT, RE2, ggml (cần các backend GPU của `gpu.md`), CUTLASS GEMM, FlashAttention và kernel `i4` (cần PTX và kiểu hẹp của `gpu-types.md` mục 10), sqlite. Mỗi thư viện có repo riêng (D-O5) và chạy theo cách nhiều agent ở mục 3, mỗi agent một hàm nóng.

**Gate chung cho số công bố:** chạy trên cùng máy, dưới khoá đo, so với bản C/C++ build ở chế độ tối ưu mà dự án đó khuyên (bật SIMD của nó), ghi phiên bản, cờ build, CPU; số công bố là trung vị và p95 từ mẫu thô.

## 6. Quyết định cho chủ dự án

| Nr | Câu hỏi | Lựa chọn | Đề xuất |
|---|---|---|---|
| D-O1 | Pilot trước sqlite | zlib; lz4; bắt đầu thẳng với sqlite | zlib: nhỏ, output so từng byte, Blood cũng so với zlib |
| D-O2 | Máy và số agent | tuỳ số nhân và RAM của máy Linux | cho biết số nhân và RAM; đề xuất nửa số nhân cho agent port, 2 nhân dành riêng cho đo |
| D-O3 | Phạm vi với sqlite | (a) chỉ các unit nóng; (b) cả sqlite sang Rux | (a) trước; (b) chỉ khi (a) cho thấy Rux nhanh hơn hoặc ngang C trên các unit đó |
| D-O4 | Thời điểm | sau N3 C2; ngay khi skill có | sau N3 C2: trước đó số đo chủ yếu cho thấy backend chưa cấp phát thanh ghi |
| D-O5 | Repo của code port | trong `rul-lang` (thư mục `oss/`); repo riêng | repo riêng cho từng dự án đích, `rul-lang` chỉ giữ script và báo cáo, để repo compiler không chứa 250 nghìn dòng C |
| D-O6 | Thư viện nào sau sqlite | danh sách mục 5 | thứ tự ở mục 5: bắt đầu bằng xxHash và BLAKE3 |
| D-O7 | Mục tiêu tốc độ đỉnh trên GPU | kernel (CUTLASS GEMM, FlashAttention, Marlin); viết lại cả bộ chạy (vLLM, TensorRT-LLM) | kernel: tốc độ nằm ở đó, phần còn lại của bộ chạy là Python và xếp lịch |
