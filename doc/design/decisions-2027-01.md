# Các quyết định làm thay chủ dự án (từ 2027-01-02)

Chủ dự án viết ngày 2027-01-02: "Làm hết plan đi, đừng hỏi lại, chỗ nào cần quyết định thì quyết giúp tôi, tôi cho phép, miễn là ghi lại quyết định đó". Tài liệu này ghi các quyết định đó: quyết gì, vì sao, cách khác. Chủ dự án đổi được bất kỳ dòng nào. "Theo đề xuất" nghĩa là lấy đúng đề xuất đã viết trong tài liệu của mục đó, ở đó có đủ phương án.

Một quyết định ở đây là hướng thiết kế, không có nghĩa phần đó đã làm. Trạng thái làm được ghi ở `master-plan.md`.

## 1. Không quyết thay

Những việc này vẫn chờ chủ dự án, dù đã cho phép quyết: chúng tốn tiền, đưa thứ gì ra công khai, ràng buộc pháp lý, hoặc là việc của người khác.

| Việc | Trạng thái |
|---|---|
| Gộp vào `develop` | chờ lời của chủ dự án; công việc nằm trên nhánh `claude/master-plan-next` |
| Đăng site (N1 P4), đăng extension, gửi code lên upstream Linux (D-L5) | không đăng, không gửi |
| Giấy phép của extension (T8) | chưa chọn; extension vẫn không phát hành (U5). Đề xuất khi cần: Apache-2.0 OR MIT như repo |
| Thuê GPU hay TPU trên cloud (D-G9) | không thuê |
| Tạo repo mới cho code port (D-O5, D-L4) | chưa tạo; cần khi N4 hoặc N6 bắt đầu |

## 2. Lỗi, crash và chứng minh

| Mã | Quyết định | Vì sao | Cách khác |
|---|---|---|---|
| Q7, Q8 của `error-handling.md` | vẫn hoãn | chủ dự án đã hoãn; chưa chương trình nào cần payload khác `i64` hay dạng ngắn thứ hai ngoài `try` | làm ngay |
| 75 (chương trình bị chặn), 77 (lỗi channel trong runtime) | giữ là kiểm lúc chạy, ghi "chưa kiểm chứng" | chứng minh không deadlock cần phân tích toàn chương trình mà bộ sinh nghĩa vụ chưa có; giả vờ chứng minh thì nguy hiểm hơn | phân tích thứ tự channel riêng, một dự án riêng |
| `--dev`, `SIGTERM`, `fsync` | theo D-CH3: giữ nguyên | chưa chương trình nào cần | làm `SIGTERM` trước |
| D-C1 | đo và đếm nghĩa vụ trước, tối ưu sau (theo đề xuất) | "đúng trước, tối ưu sau" | tối ưu ngay |
| D-C2 đến D-C5 | theo đề xuất của `compiler-perf-safety.md` mục 7 | đề xuất đã đủ chặt: so hành vi thay cho so byte, fuzz Tier 0 với native | giữ golden theo byte |

## 3. Bộ nhớ, lane, Arrow (N7)

| Mã | Quyết định | Vì sao | Cách khác |
|---|---|---|---|
| D-R1 đến D-R4 | đã xong trên `develop` với `StrPool<T>` | đã quyết trước đây | |
| D-V1 đến D-V4 | theo đề xuất: 64 byte; chứng minh không tràn cộng `wrapping_`/`sat_`; `i64`, `i32`, `f32` trước; `f16` chỉ lưu | không âm thầm sai; một quy tắc cho mọi kiểu | quấn số mặc định |
| D-AW1 đến D-AW4 | theo đề xuất: bản 1 như mục 4.2; module `arrow`; compiler sinh một cột cho mỗi trường; xoá `StrPool` sau khi A4 đạt, giữ luật cấm tham chiếu cũ | chỉ số cột chứng minh được khi compiler sinh cột | bảng mô tả đọc lúc chạy |

## 4. Site, skill, viết lại thư viện, kernel (N1, N2, N4, N6)

| Mã | Quyết định | Vì sao | Cách khác |
|---|---|---|---|
| D-S1 đến D-S4 | theo đề xuất: GitHub Pages; demo build sẵn trước, biên dịch trong trình duyệt sau | chạy được mà không cần wasm của cả compiler | playground ngay |
| D-RA1 đến D-RA4 | theo đề xuất: nguồn đầu tiên là C; thêm tham số buffer cho `@c_export` | sqlite không port từng hàm được nếu thiếu | Rust trước |
| D-O1 đến D-O4, D-O6, D-O7 | theo đề xuất: pilot zlib; chỉ unit nóng của sqlite; sau N3 C2; đích GPU là kernel | số đo trước C2 chủ yếu cho thấy backend chưa cấp phát thanh ghi | bắt đầu thẳng sqlite |
| D-L1, D-L2, D-L3, D-L6 | theo đề xuất: CRC trước; module `.ko`; một bản LTS ghim commit; atomic và ngắt chỉ khi cần | nhỏ nhất và so được từng bit | nối tĩnh |

## 5. GPU (N8)

| Mã | Quyết định | Vì sao | Cách khác |
|---|---|---|---|
| D-G1 đến D-G4, D-G6 đến D-G8, D-G10 đến D-G12 | theo đề xuất của `gpu.md` mục 12 | các lựa chọn giữ chép dữ liệu tường minh và ISA nhỏ | xem từng dòng ở đó |
| D-G5 | gate dùng bộ giả lập và Vulkan phần mềm | không có GPU thật trong môi trường chạy gate | chờ máy có GPU |

## 6. Package

| Mã | Quyết định | Vì sao | Cách khác |
|---|---|---|---|
| câu 7 của `package-config.md` | phần runtime nằm cùng file `rux.toml` (theo đề xuất) | một file, một lần xem xét quyền | file riêng |

## 7. Quyết định trong lúc làm

| Mã | Quyết định | Vì sao | Cách khác |
|---|---|---|---|
| Q9d: `try` khi nhận arena | không cho: sau `Err` arena đã bị bỏ, hàm không được trả về khi arena bị bỏ, nên chương trình viết `switch` | tự `new(r, 0)` trên nhánh lỗi có thể trap 74 đúng lúc hệ thống hết bộ nhớ, ngược với yêu cầu lỗi phải là giá trị | tự cấp lại arena; thêm hiệu ứng "hàm có thể trả về với arena đã bỏ" (đổi luật ở mọi nơi gọi) |
| D-P122: giới hạn của chứng minh | nâng 4 lần: 64 → 256 ô đọc, 32 → 128 lần ghi (cả kernel tin cậy, bộ sinh, bộ kiểm chéo); sửa luôn chỗ hai bảng của kernel đè lên nhau | chương trình thật vượt 32 lần ghi là mất chứng minh; 4 lần giống đợt nâng trước | bỏ giới hạn cứng (phải đổi cấu trúc dữ liệu của kernel) |
| D-P123 (X2): cú pháp `cap(..)` | `cap(A\|B)` hoặc `cap(A, B)`, tên quyền như dòng `cap` của chương trình; chỉ kiểm, không sinh mã | một khái niệm một tên; mọi chương trình cho cùng byte | mệnh đề `needs` riêng |
| X2: hàm không ai gọi | vẫn bị kiểm | giới hạn là lời hứa của chữ ký, không phụ thuộc ai gọi | bỏ qua như kiểm tra quyền của chương trình (D-R3) |
| X2: `expect` trong `test ... cap(NONE)` | không tính quyền của phần chạy test (ghi báo cáo ra stderr) | nếu tính thì không test nào dùng được `cap(NONE)` | bắt ghi `cap(STDIO)` |
| X2: `spawn`, `io_async` | thân worker tính vào giới hạn của hàm gọi | nếu không, một hàm `cap(TASK)` ghi file được qua worker | chỉ tính `TASK` |
| D-PK1 đến D-PK5 | kế hoạch package giai đoạn 2 và 3 (`package-plan-2-3.md` mục 4) | xem tài liệu | xem tài liệu |
| D-P124: kiểm `rux.lock` | tạo lại cả văn bản và so từng byte (không phân tích TOML của lock) | đơn giản, không có cách hiểu thứ hai của file | đọc và so từng khoá |
| D-P124: lệnh | `rul lock main.rux` (gọi `ruxc --lock`) | chỉ một lệnh ghi lock | `ruxc` tự ghi khi chưa có |
| D-P125 (X1): `gen_int` chỉ trong thân `test` | hàm phụ nhận `g: Gen` hoãn lại | build thường vẫn biên dịch hàm phụ, cần một kiểu `Gen` trong ngôn ngữ; chưa cần cho test đầu tiên | thêm kiểu có sẵn |
| X1: seed mặc định | cố định là 1, đổi bằng `--seed` | chạy lại cho cùng kết quả (tiêu chí của X1), CI lặp lại được | seed theo giờ |
| X1: thu nhỏ | băng được viết lại thành giá trị trừ cận dưới sau mỗi lần sai, rồi bỏ số, giảm theo nửa và theo luỹ thừa của 2, tối đa 400 lần chạy | số nhỏ hơn trên băng là giá trị nhỏ hơn | thu nhỏ trên băng thô |
| N1 W2: `stat` trên wasm | WASI không có bit quyền, uid, gid: mode giữ loại file thật, quyền cố định 644 (thư mục 755, link 777), uid và gid là 0 | chương trình chỉ cần loại file và kích thước; trả số giả theo máy chạy thì sai mà không ai thấy | trả -ENOSYS (mất luôn kích thước và loại file) |
| N1 W2: module không dùng `stat` | giữ y nguyên từng byte, chỉ thêm hai import khi chương trình dùng `SysStat` | host cũ không có hai hàm đó vẫn chạy được module cũ | luôn thêm |
| N1 W3: bit của NaN trên wasm | giống x86-64 từng bit (thêm vài lệnh sau mỗi phép f64) | cùng chương trình phải cho cùng kết quả trên mọi backend | để nguyên NaN của máy chạy wasm (khác nhau giữa x86 và ARM) |
| N1 W3: chương trình không có hàm | backend wasm từ chối (`ERR unsupported opcode`) thay vì ghi ra module hỏng | lỗi phải nói rõ | gói phần thân vào một hàm |
| N3 B3, B4: giới hạn 2^24 của kernel | chưa nâng, để compiler tự chứng minh phần còn lại sau | nâng giới hạn của kernel tin cậy cần phân tích tràn số trong cả ba bản (Rux, Python, Lean); không nên làm vội | nâng riêng giới hạn hằng số lên 2^30 |
| N3 B5: gate fuzz | 2.000 lượt mỗi tool, seed cố định | gate chạy nhanh và lặp lại được; lượt dài chạy tay | chạy 1 triệu lượt trong gate |
| N1 P1: trang | tiếng Anh, sinh từ `site/demos` bằng `site/build.py`, file sinh ra được commit; không thêm workflow Pages | đăng là việc của chủ dự án; một workflow có sẵn có thể tự đăng khi bật Pages | thêm workflow nhưng tắt |
| X (test và `cost`) | build test không đòi chứng minh `cost`, `iterations`, ghost function (build thường vẫn đòi) | trước đó file có `cost` không test được | bắt build test chạy kernel |
| Editor E3, E4 | đọc token trong Python, không thêm chế độ compiler; test `unknown request` đổi sang `rename` vì `hover` nay có trả lời | đủ cho hover và nhảy tới định nghĩa, và file có lỗi cú pháp vẫn dùng được | chế độ `rux --index` |
| Editor E5 | gợi ý chỉ dựa trên dòng đang gõ và chỉ mục token; module không có `export` nào thì gợi ý mọi mục (trừ arena) | file đang gõ thường chưa đúng cú pháp | chạy compiler để lấy phạm vi |
| Editor E7 | chưa làm formatter | plan ghi rõ chỉ làm khi bạn muốn và đã chọn kiểu, và đề nghị chưa làm | tự chọn kiểu và format toàn bộ nguồn |
| X3 hình thức | thư viện `rux.vio` với `fs: i64`, không thêm builtin `io_*` và tag `Io.sim` | không đụng `vfy`, ISA và chứng minh; test được ngay đường lỗi | builtin theo thiết kế 9.2 (còn có thể làm sau, `vio` dùng lại được) |
| X3 phạm vi | chỉ file; 16 file 64 KiB, 32 descriptor, 16 lỗi tiêm | đủ cho các case của thiết kế | socket, đồng hồ ảo |
| Hàm có tham số arena | được trả `SysResult` | `vio::open(fs, path, ..)` cần cả hai; bản sao theo arena xử lý như hàm thường | bắt mỗi chương trình dùng buffer chung của module |
| Hằng có sẵn trong chứng minh | `ENOENT`, `EBADF`, `O_RDONLY`, ... giờ có giá trị trong proof | trước đó `return SysResult.Err(ENOENT)` bị từ chối | viết số trần |
| `rul test` | test không `@proved` được build với `x64 --checks` | trước đó chỉ số sai trong test đọc/ghi bậy hoặc sập `Segmentation fault`; giờ là `trap 71` | build nhanh không kiểm |
| Ngân sách tài liệu | `rux-stdlib.md` giữ 46000 byte; mỗi dòng bỏ chữ `fn` đầu để đủ chỗ cho `rux.vio` | `check_ratchet.sh` không cho nâng giới hạn | nâng lên 47000 |
| N3 B3: `asm` | chỉ số đi qua `base::ix(i, len)` (thoát 1 kèm thông báo) thay vì chứng minh từng bất biến; hai chỗ đọc nóng nhất và các chỗ ghi `r_out` guard tại chỗ | đủ để kernel nhận, không đổi output, dễ soát | viết `requires`/`invariant` cho từng hàm |
| N3 B3: giới hạn của `asm` | bộ đệm của section không quá khoảng 16 MiB (link_meta, ffi khoảng 4 MiB; export, pool khoảng 1,9 MiB), image ra không quá 16 MiB; trước đó đến max của arena (tới 256 MiB) | kernel chỉ nhận hằng đến 2^24 và quyết định trước là không nâng | nâng `LIMIT` của kernel |
| Phát hiện khi làm B3 | lời gọi hàm đứng trước `sys_exit` trong một nhánh làm proof mất thông tin độ dài của arena sau `if`; chưa sửa bộ sinh nghĩa vụ | bảo thủ (chỉ từ chối nhầm, không chấp nhận nhầm) | sửa bộ sinh, cần soát kỹ vì là phần tin cậy |
| N2: thư viện `--shared` | `x64` của thư viện luôn chạy với `--checks` (`ruxc` và `rul build --shared`, x86_64) | thư viện không có nghĩa vụ chứng minh; trước đó chỉ số sai từ C làm sập tiến trình gọi, giờ là status 71 | chứng minh hàm export |
| N2 B1: pilot CRC-32 | thư viện build bằng `--allow-unverified`, chương trình thì chứng minh đủ; ghi rõ hai gate chưa đạt | chưa có nghĩa vụ chứng minh cho `--shared` | chờ có chứng minh cho export |
| X4: `@sched` | không đi cùng `(g: Gen)`; lịch là tham số thứ hai của tiến trình test; mặc định 50 lịch, mỗi lịch 64 lựa chọn (0 là không đổi task); `try_*` thất bại luôn nhường | đủ để bắt lỗi phụ thuộc thứ tự và phát lại được | duyệt hết mọi lịch |
| X4: runtime | bộ lập lịch là một blob riêng | chương trình thường giữ nguyên byte | gộp vào `sys.S` chung |
| X4: chưa làm | đồng hồ ảo; task đang kẹt trong syscall thì test hết giờ | ngoài phạm vi bước này | ảo hoá cả syscall |
| E6: tree-sitter | từ khoá viết trong `grammar.js` và bắt buộc có trong `words.json` (trừ `gpu`, `on`, `workgroup`); thêm `tree-sitter-cli` 0.26.13 cho test; Helix dùng bộ query riêng | màu cho Neovim, Helix, Zed từ một grammar | sinh grammar tự động |
| D-N50: vùng chỉ đọc của `@c_export` | hàm trong module nhận được; bản sao của hàm giữ trạng thái `leased` của bên gọi nên `vfy` từ chối mọi lệnh ghi. Cùng một hàm, cùng một vùng, vừa gọi chỉ đọc vừa gọi ghi thì bị từ chối | an toàn dựa vào bộ kiểm có sẵn, sai thì bị từ chối chứ không được nhận | bỏ kiểm trạng thái cho hàm module |
| D-P127: `grow` qua tham số vùng | bên gọi quên độ dài cũ; lời gọi chỉ làm mất độ dài khi hàm được gọi có thể đổi nó hoặc không chắc | vá lỗ hổng ghi ngoài mảng mà assembler vẫn chứng minh được | quên độ dài sau mọi lời gọi |
| N3 B3: `aarch64` | bỏ khai báo `effects` của backend (bộ chứng minh không đổi); đầu vào quá lớn thì in thông báo và thoát 1; output tối đa 16 MiB | không phải sửa phần tin cậy | sửa `rx/ob5.rux` |
| Tối ưu compiler: thứ tự | vá lỗ hổng an toàn trước; rồi đo `x64`, gộp hai bộ sinh mã x86_64, giảm spill và giữ thêm giá trị trong thanh ghi, builtin mặt nạ byte và `ctz`, cuối cùng vector và SHA | đúng trước nhanh sau; gộp trước để mỗi cải tiến viết một lần; bước lớn nhất để cuối | làm vector trước |
| Chỉ số khối `data`, gather, `nul()` | kiểm lúc chạy (trap 71), giữ cả trong bản đã chứng minh; chưa thêm nghĩa vụ chứng minh | hàm đọc `d0[off+i]` sẽ không chứng minh được; kiểm lúc chạy đóng lỗ hổng ngay | bắt buộc chứng minh |
| `rorx`, `andn` trong mã x64 | chưa dùng | cần CPU có BMI1/BMI2; CPU cũ chạy sẽ sập (SIGILL) | dùng sau khi có cờ chọn CPU |
| N6 (chuyển hàm Linux) | bỏ, theo lời chủ dự án; thay bằng N9: chuyển app assemblium sang Rux | N6 quá lớn; assemblium cho mốc so trực tiếp với assembly | không |
| Thứ tự chuyển assemblium | kiểm kê, rồi băm/mã hoá/nén, PNG, tách từ HTML/CSS, H.264, máy ảo JS và phần còn lại; đặt ở `examples/assemblium/`, giữ giấy phép MIT | phần nóng và nhỏ cho biết sớm compiler thiếu gì | chuyển lần lượt theo thư mục từ đầu |
| D-N51: `a[i] = f()` khi `f` làm region ngắn lại | chứng minh lại chỉ số sau vế phải khi độ dài bị quên | sửa đúng chỗ, chương trình cũ không đổi vẫn qua | luôn tính vế phải trước rồi mới chứng minh chỉ số |
| Thứ tự tối ưu compiler sau A1 | S5 (lệnh vector, SHA, làm builtin) lên trước S2 (gộp hai bộ sinh mã) | assembly dùng lệnh đặc biệt nhanh hơn Rux 5 đến 7 lần, sinh mã thường chỉ kém khoảng 1,5 lần | gộp bộ sinh mã trước |
| Vector số nguyên cho `fn` thường (`simd-builtins.md` 4.2) | cách B: thêm kiểu giá trị 128 bit (`u8x16`, `i16x8`, `u32x4`), bản đầu chỉ dùng SSE2; D-V1 giữ nguyên cho cột | đúng một thanh ghi, mọi CPU x86-64 có sẵn nên không lo `SIGILL` | chỉ dùng lane 64 byte; mỗi việc một builtin theo vùng |
| Lệnh mở rộng của CPU (SHA-NI, AVX2) | chỉ qua builtin dạng "thử" (trả 0 khi CPU không có), chương trình viết đường thường | không cần luật chứng minh mới, không sập trên CPU cũ | tự phát lệnh theo CPU của máy build |
| D-N53: tràn `i64` (`overflow.md`) | chương trình dừng với trap 79, cả trong bản đã chứng minh; muốn quấn vòng thì viết `wrapping_add/sub/mul`; chưa cài đặt, chưa đo giá | kết quả sai mà im lặng nguy hiểm hơn dừng; chứng minh không được với cận ±2^63 | bắt chứng minh không tràn; giữ quấn vòng |
| `vector128.md` | duyệt phạm vi mục 2 và các bước V1 đến V6 | thực hiện quyết định cách B ở trên | hoãn tới khi làm lane 64 byte |
| D-N55: thời điểm bật chặn tràn mặc định (chủ dự án chọn, 02/01/2027) | bật sau khi phần tối ưu compiler làm chương trình nhanh hơn; đo lại giá ngay trước khi bật; tới lúc đó cờ `--overflow-trap` mặc định tắt | giá hiện đo +2% đến +21%, mục tiêu đang là tốc độ | bật ngay; không bật |
| V3: giá trị vector trong bộ tối ưu | 16 byte trong khung hàm cho mỗi giá trị, thanh ghi `xmm` là bộ đệm ghi xuyên trong một đoạn thẳng (`x6/ovec.rux`) | không đụng bộ cấp phát thanh ghi và các lượt dời, chép 8 byte, nên ít chỗ sai; đã nhanh hơn bộ cũ 8 lần | thêm lớp thanh ghi vector vào `x6/ora` |
| D-P128: dung lượng sau `move` | bản đã chứng minh vẫn so độ dài mới với dung lượng bộ đệm đang giữ, vượt thì trap 74 (cả hai bộ sinh mã) | bộ chứng minh chỉ biết max khai báo, không biết bộ đệm nào đang ở slot; không có phép so thì ghi được ra ngoài | đưa dung lượng vào nghĩa vụ chứng minh |
| D-P129: đệ quy sâu khi có `DIVERGE` | bản không kiểm tra (Linux x86_64) so con trỏ stack với một đáy trong hàm đệ quy (và khung trên 512 byte; mọi hàm nếu có chuỗi hơn 256 hàm không đệ quy), thấp hơn thì trap 78; đáy là đáy stack cộng 1 MiB (stack chính 64 MiB), task cộng 256 KiB (8 MiB) | chương trình đang chạy được thì vẫn chạy, chỉ segfault đổi thành trap; đo `fib`: chậm thêm khoảng 25%, vẫn nhanh hơn `--checks` | giữ giới hạn 4096 khung như `--checks` (rẻ hơn về mã nhưng chặn đệ quy sâu đang chạy được); trang canh và bắt `SIGSEGV` (không tốn lúc chạy nhưng khung lớn có thể nhảy qua trang canh) |
