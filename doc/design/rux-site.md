# Kế hoạch: trang giới thiệu Rux, và những gì backend wasm phải sửa cho nó

Trạng thái: PLANNED (2026-12-28); W1, W2 và W3 của backend wasm đã xong (2027-01-02, trên `claude/master-plan-next`). Trang (P1, phần S0, S1, S2, S4, S5, S6) nằm ở `site/`, chưa đăng. Mục N1 của `doc/design/master-plan.md`. Viết trên `develop` tại `2b9af35`.

Yêu cầu của chủ dự án: một trang GitHub Pages giới thiệu Rux, ấn tượng như https://blood-lang.org/, có các tính năng mới của Rux; có thể phải sửa backend wasm.

## 0. Tóm tắt

| Việc | Hôm nay | Đề xuất |
|---|---|---|
| trang của Rux | không có. `rul-lang.org` (homepage của repo) là trang cũ của Rul (16 byte mỗi lệnh, workbench, roadmap); GitHub Pages của `nhanfu/rul-lang` đang tắt | trang tĩnh trong `site/` của repo, mỗi mục một tính năng có demo, deploy bằng GitHub Actions |
| demo chạy trong trình duyệt | không có | v1: chương trình Rux dịch sẵn ra wasm, chạy trong trang. v2: dịch Rux ngay trong trình duyệt (compiler chạy bằng wasm) |
| backend wasm | 50 ca của `check_wasm` giống native; thiếu SysStat, f64, cột, channel, task, FFI | sửa lỗi module lớn (mục 3.1), SysStat, f64, host cho trình duyệt, lịch tất định cho channel |
| số đo trên trang | chưa có số nào đo lại sau khi bỏ Rust | chỉ đưa số đã đo bằng script trong repo, kèm lệnh chạy lại (lấy từ N3) |

## 1. Blood làm gì (đọc ngày 2026-12-28)

Trang https://blood-lang.org/ có thứ tự: thanh trên (changelog, GitHub, Discord, Editors) và một khung lệnh cài đặt kiểu terminal; hero "Blood: a stupidly fast language for building anything" với ba dòng dẫn tới các mục dưới và một cảnh báo "early pre-alpha"; rồi mỗi tính năng một mục, mỗi mục có **một demo tương tác nhỏ** và đoạn code thật:

really fast (biểu đồ cột có tab, bảng thời gian, link tới repo benchmark), metaprogramming (`@derive` với bốn demo nhỏ), model checking (cửa khoá khí, đường ngắn nhất tới lỗi), native ui (drum machine), property tests (két sắt, ca sai được thu nhỏ), effects (`needs`, `provide`, `fails`), incremental compilation (đồ thị, sửa thân hay sửa chữ ký), refinement types (`Month` với thanh trượt, ví dụ không compile), WebAssembly (mô phỏng chất lỏng WebGL2 viết bằng Blood), no lifetime annotations, concurrency (dòng thời gian `all`, `race`, `scope`), zero unsafe (SIMD và mã x86-64 sinh ra). Chân trang có `llms.txt`.

Điều đáng học: (1) mỗi tính năng là một demo bấm được, không phải đoạn văn; (2) code mẫu là code thật, chạy được; (3) benchmark có link tới script; (4) nói thẳng trạng thái pre-alpha. Blood **không** có playground dịch code trong trình duyệt; demo là chương trình dịch sẵn.

## 2. Nội dung trang Rux

Nguyên tắc: chỉ nói điều repo làm được hôm nay, mỗi điều có một gate trong repo. Cái gì chưa làm thì ghi "planned" và link tới tài liệu.

| # | Mục | Demo | Nguồn trong repo | Sẵn sàng |
|---|---|---|---|---|
| S0 | Hero, cài đặt, cảnh báo trạng thái | khung lệnh: `install.sh`, `rul new`, `rul test`, `rul build` | `install.sh`, `rux/cl/` | cần kiểm `install.sh` còn trỏ đúng (nó trỏ tới `rul-lang/rul`) |
| S1 | Không crash: lỗi bị chặn lúc compile | sửa `a / b` thành có guard, xem lời từ chối biến mất; bảng mã trap 70 đến 78 và cái nào đã được chứng minh | `crash-proof-plan.md`, `rux/tests/crash` | có (72, 73, 74, `requires`); 78 và `@bound` ghi là đang làm |
| S2 | Kiểu có điều kiện | `type Month = i64 where ...` với thanh trượt, ví dụ không compile | `learn-from-blood.md` mục A | có (đợt 1) |
| S3 | Region có `max`, không heap | thanh hiển thị bộ nhớ tối đa của chương trình tính lúc compile | `rux-allocator.md`, P2 của crash-proof (`mem <N>`) | một phần: tổng `max` cần P2 |
| S4 | Chi phí được chứng minh | hàm sort với `cost` trên và dưới, đếm bước thật bên cạnh | `cost-coverage.md`, `examples/sort` | có (fixed loop); T6 là planned |
| S5 | Lỗi bên ngoài là giá trị | mở file không có, tạo file rồi chạy tiếp; R7' | `error-handling.md` | có Q1, Q2 |
| S6 | Test trong source | khối `test`, `expect_eq`, báo cáo của `rul test` | `rux-test.md` S1 đến S7 | có. Property test (X1) và lịch tất định (X4) là planned |
| S7 | Channel và task không chia sẻ bộ nhớ | dòng thời gian hai worker và một channel | `rux-io.md` | cần wasm chạy channel (mục 3, W6) |
| S8 | Model checker | mô hình `packages/verify/models/cancel.rux`: đường ngắn nhất tới vi phạm | `packages/verify` | có V0, V1 |
| S9 | Nhanh và nhỏ | bảng benchmark, kích thước file chạy, thời gian compile | N3 (`compiler-perf-safety.md`) | **chưa**: chờ đường cơ sở của N3, giai đoạn A |
| S10 | Chạy trong trình duyệt | một chương trình Rux dịch ra wasm chạy ngay trong trang (ví dụ trực quan hoá sort, hoặc mô phỏng dùng f64) | `rux/wasm` | cần W1, W3 (mục 3) |
| S11 | Viết lại code có sẵn sang Rux | tóm tắt rux-anything và kết quả N4 | `rux-anything.md`, `rewrite-oss.md` | sau N2, N4 |
| S12 | Cho agent | `llms.txt`, `rul guide`, chẩn đoán JSON | `learn-from-blood.md` mục F | có một phần |

Thứ tự trên trang (đề xuất): S0, S1, S2, S4, S3, S5, S6, S7, S8, S10, S9, S11, S12. Mở đầu bằng "không crash, được chứng minh lúc compile" vì đó là điều Blood và Rust không có (Blood kiểm `requires` lúc chạy, xem `learn-from-blood.md` mục 0).

## 3. Backend wasm: cần sửa gì

Kiểm ngày 2026-12-28 trên `2b9af35`, máy có node 22:

- `check_wasm`: 50 ca giống native (chạy lại ngày 2026-12-28).
- Dịch chính các công cụ của compiler sang wasm: ảnh `.rl` của `rux/rux.rux` (front end) bị từ chối với `ERR unsupported opcode 76` (SysStat). Ảnh của `rux/asm.rux` và `rux/vfy.rux` được dịch ra file (153 KB và 235 KB), nhưng node từ chối cả hai: `CompileError: expected 734 bytes, fell off end` và `expected 40 bytes, fell off end`. Đọc phần đầu file: header của code section ghi 7.322 byte, trong khi code thật dài hơn nhiều, nên sau đó node đọc lệch. Nghi là chỗ vá LEB128 5 byte của kích thước section làm mất bit cao khi section lớn; **chưa tìm nguyên nhân**.

| Bước | Việc | Test đỏ trước | Gate |
|---|---|---|---|
| W1 | Sửa module lớn. XONG (kiểm 2027-01-02: `asm.wasm` cho ra byte giống `rux/build/asm` trên 167 file `.rul` của `rux/tests`) | ảnh của `asm.rux` dịch ra wasm phải được `WebAssembly.Module` nhận | `asm.wasm` chạy trên mọi `.rul` của `rux/tests` cho ra `.rl` giống byte với `rux/build/asm` |
| W2 | SysStat (0x76). XONG (`rux.wasm` dịch chính `rux.rux` ra văn bản giống bản native, ca cuối của `check_wasm.sh`) | một ca gọi `sys_stat` | front end `rux` chạy được bằng wasm; mode, uid, gid khác native thì ghi rõ trong README, như các khác biệt đã ghi |
| W3 | f64 (và `i64_sat`). XONG (20 ca `wp-tier0-f64` và các ca NaN, cast của `check_wasm.sh` cho cùng bit với native) | các ca f64 của `rux/golden` | cùng kết quả với native trên các ca f64 |
| W4 | Host cho trình duyệt. XONG trừ phần chạy trong trình duyệt không đầu (máy này không có): `web/host.js`, `check_wasm.sh` chạy mọi ca qua nó bằng node | `run.js` hôm nay chỉ chạy trong node. Viết `rux/wasm/web/host.js`: WASI tối thiểu trong trình duyệt, hệ file trong bộ nhớ (stdlib, file của người dùng), stdin là ô soạn code | cùng ca của `check_wasm` chạy trong một trình duyệt không đầu (headless) cho cùng kết quả |
| W5 | Byte kết quả khi `main` trả về bình thường (khác biệt đã ghi trong README). ĐÃ CÓ SẴN (kiểm 2027-01-02: giống native) | ca `cap STDIO` trả về bình thường | giống native |
| W6 | Channel và task trên wasm: một thread, lịch tất định | ca channel của `rux/tests` | cùng kết quả với native. Dùng chung thiết kế với bộ lập lịch tất định X4 của `rux-test.md` |
| W7 | Compiler trong trình duyệt: `rux`, `asm`, `vfy`, `wasm` đều là wasm; trang dịch code người dùng gõ rồi chạy | | thời gian dịch một ví dụ 50 dòng trên trang dưới 2 giây (đo); kết quả giống `ruxc` native |

Chưa làm trong mục này: cột và SIMD trên wasm, socket, FFI, thư viện chia sẻ. Proof kernel (`oblig`) trong trình duyệt cũng chưa: v2 có thể dịch ở chế độ `--dev` trong trình duyệt và ghi rõ "chưa chứng minh", hoặc đưa cả kernel sang wasm (quyết định D-S2).

## 4. Kỹ thuật của trang

- Thư mục `site/` của repo: HTML, CSS, JS thuần, không framework, không build bằng npm (giữ tinh thần không phụ thuộc). Mỗi demo là một file JS nhỏ cộng một file `.wasm` dịch từ `site/demos/*.rux` bằng toolchain trong repo.
- `site/check_site.sh`: dịch lại mọi demo, so `.wasm` với bản đã commit, kiểm mọi đoạn code trên trang compile được (code trên trang lấy từ file `.rux`, không chép tay), kiểm link nội bộ.
- Deploy: workflow `.github/workflows/pages.yml` đẩy `site/` lên GitHub Pages. Bật Pages là thiết lập của repo, chủ dự án làm. Mỗi lần đăng là một lần công khai, nên cần chủ dự án đồng ý trước khi bật workflow.
- `site/llms.txt` sinh từ `rux-guide.md` và `rux-diagnostics.md` (đã có bộ sinh ở F1).
- Không dùng logo hay hình của Blood; chỉ học cách bố cục.

## 5. Các bước

| Bước | Việc | Gate | Phụ thuộc |
|---|---|---|---|
| P1 | Khung trang, S0, S1, S2, S4, S5, S6, S8 với code thật, demo dịch sẵn chỉ dùng i64. XONG trừ S8 (2027-01-02): `site/build.py` sinh trang từ `site/demos`, gate `rux/check_site.sh`. Chưa xem bằng trình duyệt thật (máy này không mở được trang local) | `check_site.sh` qua; xem trên máy local | W1, W4 (cho demo chạy trong trang) |
| P2 | S10 (demo wasm có f64), S7 | | W3, W6 |
| P3 | S9 benchmark | mọi số có lệnh chạy lại trong repo | N3 giai đoạn A |
| P4 | Đăng | chủ dự án đồng ý | P1; quyết định D-S1 |
| P5 | Dịch trong trình duyệt (playground) | W7 | W1 đến W4, W7 |
| P6 | S11 | | N2, N4 |

## 6. Quyết định cho chủ dự án

| Nr | Câu hỏi | Lựa chọn | Đề xuất |
|---|---|---|---|
| D-S1 | Trang ở đâu | (a) GitHub Pages của `nhanfu/rul-lang` (`nhanfu.github.io/rul-lang`); (b) thay trang `rul-lang.org` hiện có (trang của Rul cũ); (c) tên miền mới cho Rux | (a) trước, vì không đụng trang đang chạy; trỏ tên miền sau khi trang ổn |
| D-S2 | Playground | (a) chỉ demo dịch sẵn, như Blood; (b) dịch trong trình duyệt ở chế độ `--dev`; (c) dịch và chứng minh trong trình duyệt | (a) cho bản đầu; (b) khi W7 xong; (c) khi kernel chạy được bằng wasm |
| D-S3 | Ngôn ngữ của trang | tiếng Anh; tiếng Anh và tiếng Việt | tiếng Anh trước (trang Rul cũ có 12 bản dịch, nên thêm sau cũng được) |
| D-S4 | Có so sánh với Blood, Rust, Zig trên trang không | có bảng so sánh; chỉ số đo của Rux | chỉ số đo của Rux và bảng "đã chứng minh lúc compile / kiểm lúc chạy" có nguồn; không bảng chấm điểm ngôn ngữ khác |
