# Học gì từ Blood: kế hoạch cho Rux

Trạng thái: đợt 1 đến 3 đã làm và đã merge vào `develop` (2026-12-28, `5239cef4`); xem mục 6.1. Phần còn lại là đề xuất. Viết ngày 2026-12-27 trên `develop` tại `91e6a0df`.

Nguồn: mã nguồn Blood ở `github.com/anomalyco/blood`, commit `c706b306` (2026-12-27, khớp bản v0.0.25), clone nông, chỉ đọc. Không chạy build, script hay installer nào của Blood, nên các con số về tốc độ (0.2 giây, kích thước wasm) là lời của README, chưa đo lại. Đường dẫn dạng `pkg/ui/...`, `compiler/...`, `std/...` là trong repo Blood; `doc/...`, `rux/...` là trong repo này.

Ngoài phạm vi: test theo tính chất (seed, tape, thu nhỏ, `--replay`), `cap(...)` theo hàm và `Io.sim` để thay I/O khi test, lập lịch tất định khi test. Các phần đó do `doc/design/rux-test.md` (nhánh `claude/rux-test-design`) thiết kế. Mục 5 liệt kê những gì đọc được ở Blood mà thuộc về thread đó.

## 0. Tóm tắt

Blood là một ngôn ngữ kiểu Rust không có lifetime: kiểm tra ownership lúc biên dịch, còn lại kiểm tra lúc chạy. `.github/SECURITY.md` nói rõ: "`requires` and `ensures` are checked while the program runs. They are not proofs". Bộ chứng minh `compiler/prove` chỉ bỏ được các kiểm tra chỉ số, tràn số, chia 0 khi chứng minh được, và không có SMT. Về độ an toàn, Rux đã đi xa hơn. Thứ đáng học ở Blood là **thiết kế thư viện và công cụ**: UI một engine cho mọi nền tảng, model checker, service tĩnh, cache kiểm tra theo chữ ký, và các thứ làm cho agent dùng ngôn ngữ dễ hơn.

| # | Tính năng | Ưu tiên | Thay đổi ở đâu | ISA |
|---|---|---|---|---|
| A | Kiểu có điều kiện (`type Month = i64 where ...`), chứng minh lúc biên dịch | Cao | front end, nghĩa vụ chứng minh | không đổi |
| B | Ghi `mut`/`move` ở chỗ gọi, và `linear struct` do người dùng khai báo | Cao | front end | không đổi |
| C | Cache chứng minh theo chữ ký: sửa thân hàm không chứng minh lại nơi gọi | Cao | driver `rulc`, cache | không đổi |
| D | UI thống nhất: một engine Rux, host mỏng theo nền tảng | Cao (dài hạn) | package mới, FFI, shared lib | không đổi |
| E | Model checker cho thiết kế (`packages/verify`) | Trung bình cao | package mới | không đổi |
| F | Tính năng cho agent: test chống lệch tài liệu, `rul guide`, JSON diag có phiên bản | Trung bình cao | công cụ, tài liệu | không đổi |
| G | GPU: handle tuyến tính, struct ABI sinh từ một nguồn, kernel Rux sang WGSL | Trung bình (sau D) | package, backend mới | dùng `pol=gpu`, `CAP_GPU_DISPATCH` đã có |
| H | `race`, `all`, `with_timeout` trên `Group`/`Future` | Trung bình | `std.io` | không đổi |
| I | Chọn cài đặt `Io` lúc biên dịch, và lớp bọc (log, retry) | Trung bình | front end, `std.io` | không đổi |
| J | `@derive` cho JSON và tham số dòng lệnh | Trung bình | front end | không đổi |
| K | Hot reload: giữ region, thay code | Thấp (sau M7) | runtime, RLFX | không đổi |
| L | Gói thư viện cho việc của bạn: decimal, csv, regex có giới hạn, giao thức Postgres | Thấp đến trung bình | packages | không đổi |

Không có mục nào cần opcode mới. G dùng hai thứ ISA v1 đã để dành: gợi ý `pol=gpu` và bit `CAP_GPU_DISPATCH = 0x04` (`doc/rul_isa_card_v1.md`).

## 1. Blood trong vài con số

| Phần | Dòng `.blood` | Ghi chú |
|---|---|---|
| compiler | 1,82 triệu (2.358 file) | viết bằng Blood; backend chính là LLVM, có backend x64/arm64 riêng cho chế độ dev |
| std | 544 nghìn | |
| pkg (88 gói) | 1,65 triệu | UI, SQL, HTTP/2, TLS, parquet, regex, tree-sitter, ... |
| apps (24) | 391 nghìn | bản sao grep, fd, jq, terminal `bterm`, ... |

Trong compiler (không tính test / test): `own` 48k / 73k, `prove` 30k / 51k, `check` 65k / 98k, `eval` (máy ảo BIR) 39k / 71k. Code test nhiều hơn code thật ở gần như mọi thư mục.

## 2. Ràng buộc của Rux dùng để lọc

1. Không crash: mọi trap dự đoán được phải bị chặn lúc biên dịch (`crash-proof-plan.md`).
2. Chứng minh lúc biên dịch: `requires`/`ensures`/`invariant`/`cost` được kernel chứng minh, có mô hình Lean.
3. Bộ nhớ là region có `max` cố định, không có con trỏ heap; region parameter (`module-state.md`, D-N23 đến D-N32).
4. Không chia sẻ bộ nhớ giữa task: chỉ channel, không mutex, không atomic (`rux-io.md` D4).
5. ISA v1 đóng băng.
6. Quyền là `cap` của chương trình, và grant theo gói trong `rux.toml` (`package-config.md`).
7. Không closure, không gọi lại (callback) được lưu.

## 3. Từng tính năng

### A. Kiểu có điều kiện, chứng minh lúc biên dịch

**Blood làm thế nào.** `type Month = u8 where self >= 1 && self <= 12`. `compiler/check/sig/law.blood` tách điều kiện theo `&&`; mệnh đề nào so `self` với hằng thì thành khoảng `InSpan { lo, hi }`. Có ba cách tạo giá trị (`compiler/check/contracts/refine.blood`, 873 dòng):

- `Month(x)`: **kiểm tra lúc chạy**, sai thì trap.
- `Month.check(x)`: trả `Option`.
- Gán thẳng từ kiểu gốc: chỉ khi bộ phân tích khoảng (`cfg_passes/range.blood`) chứng minh được, và **chỉ với kiểu gốc không dấu**. Thông báo lỗi nói thẳng: "the checker proves a refined type's rule only over an unsigned base".

Phần hay: niche. `compiler/link/types.blood` gộp các khoảng thành một `WrappingRange`, `compiler/codegen/layout.blood` dùng các giá trị bị loại làm chỗ cho `None`, nên `Option<Month>` chỉ 1 byte (`None` = 13).

**Hợp với Rux không.** Rất hợp, và Rux làm tốt hơn được. Kernel của Rux đã chứng minh `requires` ở mỗi chỗ gọi với mọi kiểu số, nên không cần lối "kiểm tra lúc chạy rồi trap".

**Rux cần gì.**
- Front end: `type NAME = T where E`, với `E` dùng `self` và theo quy tắc của `requires` (thuần, không vòng lặp, dùng được hàm ghost như `imath::min`).
- Mỗi chỗ một giá trị kiểu `T` thành `NAME` (gán, đối số, `return`, ghi vào region phần tử `NAME`) sinh một nghĩa vụ `E[self := giá trị]`. Mỗi chỗ đọc `NAME` thêm `E` làm giả thiết. Đây là cùng cơ chế với `requires`/`ensures`, nên kernel, certificate và Lean không đổi.
- Cho dữ liệu từ ngoài: dùng guard `if E { ... }` trước khi gán (kernel lấy điều kiện của `if` làm giả thiết), hoặc một hàm `NAME::check(x) -> bool` sinh sẵn.
- Region có phần tử `NAME`: `region months: Month len 12` cho kernel biết mọi phần tử thoả `E` (bất biến của region, kiểm ở mọi lần ghi).
- Niche: để sau, vì Rux chưa có `Option` là giá trị cục bộ (U2 trong `rux-types.md`).

**Đề xuất.** Làm sớm. Nó giảm số `requires` phải viết lặp lại (chỉ số tháng, cổng mạng, mã lỗi âm của `SysResult.Err`), và các điều kiện đó đi cùng dữ liệu qua region và module.

### B. Ghi cách mượn ở chỗ gọi, và kiểu tuyến tính do người dùng khai báo

**Blood làm thế nào.** Tham số mặc định là mượn đọc; `mut x: T` là mượn ghi độc quyền; `move x: T` là chuyển quyền. Chỗ gọi phải ghi đúng: `f(x)`, `f(mut x)`, `f(move x)` (`compiler/check/call/args.blood`, lỗi `convention_mismatch`). `move` được bỏ khi đối số là giá trị mới (hằng, kết quả gọi hàm). Truyền cùng một chỗ hai lần mà một lần là `mut` bị từ chối (`call_aliases`).

`linear struct` do người dùng khai báo phải được dùng đúng một lần (`linear_not_consumed`): `Task`, `Fd`, các handle GPU (`pkg/gpu/handles.blood:260`), nhóm layout của UI (`pkg/ui/view.blood:95`, `pub linear struct Group`).

**Hợp với Rux không.** Hợp. Rux đã tính hiệu ứng region của mỗi hàm (`func_region_effect`, D-N32) và đã có kiểu tuyến tính dựng sẵn (`Future`, `Group`, `Queue`, `SysResult`). Cái còn thiếu là người đọc (và agent) thấy được ở chỗ gọi.

**Rux cần gì.**
- Front end: ở chỗ gọi hàm có region parameter, `f(mut xs)` khi bản sao của `f` ghi vào `xs`, `f(xs)` khi chỉ đọc. Ghi sai thì lỗi, có gợi ý sửa. Thông tin đã có trong `func_region_effect`, chỉ cần so.
- `f(move r)` cho region chuyển quyền (đã có ở `group.async`, channel send, S2), và cho giá trị tuyến tính.
- `linear struct NAME { ... }`: front end kiểm tra như `Future` (S3, S8 trong `rux-io.md`). Cần trước D (token nhóm UI) và G (handle GPU).
- Không cần: lifetime, origin của view. Rux không có tham chiếu là giá trị.

**Đề xuất.** Làm cùng đợt với A. Đây là thay đổi cú pháp, nên cần chuyển code cũ (xem mục M, `rul rewrite`). Đề xuất bắt buộc với code mới, cảnh báo với code cũ trong một bản.

### C. Cache chứng minh theo chữ ký

**Blood làm thế nào.** Một bộ truy vấn kiểu Salsa (`compiler/query/`, 139k dòng; giao kèo ở `pkg/core/query.blood`). Mỗi bước chỉ đọc qua `observe(selector)`, và mỗi lần đọc (kể cả "không có") vào khoá cache cùng digest BLAKE3. Kết quả chia thành phần (`Signature`, `Effects`, `CheckedUnit`, `Verdict`, ...). Điểm then chốt ở `query/stage_unit.blood`: "A type used inside the body is not a dependency of its callers". Sửa thân hàm không làm bẩn nơi gọi nếu phần `Signature` và `Effects` không đổi. README nói sửa một dòng trong 3,6 triệu dòng được kiểm tra trong khoảng 0,2 giây (chưa đo lại).

Điểm yếu Blood tự nhận (`docs/features/ownership-spec.md`): ownership được suy ra từ thân hàm, nên "an edit to a body can make a caller fail". Chữ ký thật của Blood phụ thuộc vào thân hàm.

**Hợp với Rux không.** Hợp hơn ở Blood. Hợp đồng của Rux là tường minh: `requires`, `ensures`, `cost`, `effects`. Nghĩa vụ ở một chỗ gọi chỉ phụ thuộc vào hợp đồng của hàm được gọi, không phụ thuộc thân. Hiện `rulc` kiểm mỗi module hai lần (D-N12: một mình, rồi cùng chương trình), `std_big_int` từ 0,6 lên 1,3 giây; `RUX_OBLIG_CACHE` đã có nhưng theo cả chương trình.

**Rux cần gì.**
- Digest cho mỗi hàm gồm hai phần: hợp đồng (tham số, `requires`, `ensures`, `cost`, `func_region_effect`, kích thước region nó thấy) và thân.
- Khoá cache cho nghĩa vụ của thân hàm f = digest thân f + digest hợp đồng của mọi hàm f gọi + kích thước region (D-N12 nói kích thước bộ nhớ chung phụ thuộc chương trình, nên phải vào khoá).
- Kết quả "đã chứng minh" được giữ theo khoá. Không bao giờ giữ "thất bại".
- Kiểm tra: build lạnh và build ấm phải cho cùng kết quả trên một chuỗi sửa ngẫu nhiên (Blood có `tools/diff-fuzz` làm việc này; xem mục 5).

**Đề xuất.** Làm sớm, ngay sau khi các module đã tách (D-N42). Đây là thứ làm vòng sửa-kiểm của agent nhanh hơn nhiều nhất.

### D. UI thống nhất

**Blood làm thế nào.** Một engine viết bằng Blood (`pkg/ui`, khoảng 78k dòng code, 140k dòng test), và một host gốc cho mỗi nền tảng bằng C/Objective-C (khoảng 64k dòng). Hai bên gặp nhau ở một giao diện C phẳng, 59 hàm (`pkg/ui/host/abi.blood`, `extern service WindowHost`). Trung tâm là:

```
fn present_frame(host, quads: [QuadInst], tris: [TriInst], icons: [IconRun], runs: [TextRun],
                 text_bytes: [u8], strokes: [StrokeInst], images: [ImageInst], clips: [ClipRect], flags, ...) -> u64
```

Mọi thứ đi qua ranh giới là mảng phẳng các bản ghi cố định cộng handle `u64`, không có con trỏ.

| Phần | Cách làm | File |
|---|---|---|
| Mô hình app | kiểu Elm: `draw(s, mut View<Msg>)` khai báo khung hình; `on(mut s, move msg, cmds) -> Cmds` là chỗ duy nhất đổi state, và thuần | `pkg/ui/step.blood`, `app.blood` |
| Vòng lặp | engine **trả quyền điều khiển** cho bên gọi: `Pump<Msg> = Done \| Draw \| On{msg}`. Không lưu callback nào | `pkg/ui/window/run.blood` (302 dòng) |
| Cây view | structure-of-arrays: khoảng 40 cột `Vec` (`kind`, `w`, `h`, `parent`, `end`, `style`, `msg`, ...), nút theo thứ tự trước, `end[i]` là chỗ hết cây con. Chữ nằm chung trong một mảng byte | `pkg/ui/view.blood` (3.554), `slab/slab.blood` |
| Định danh nút | băm phân cấp 64 bit `Id.child(name)`, ổn định qua các khung hình | `pkg/ui/ui.blood` |
| Bộ nhớ | mọi cột được cấp khi mở cửa sổ, mỗi khung chỉ xoá, không giải phóng. Hàm nóng có `@budget(max_heap_allocs: 0)` (kiểm lúc chạy) | `pkg/ui/step.blood` |
| Layout | hai lượt (rộng rồi cao), mỗi lượt quét lên rồi xuống, không đệ quy. `Fixed`/`Fill`/`Hug`, grid, list ảo dùng cây Fenwick. Mọi float qua `nonneg_f32` (NaN, vô cực, âm thành 0) | `pkg/ui/slab/layout.blood` (1.328) |
| Hành động | đích là dữ liệu `{owner{key,gen}, window, epoch, action:u32}`; comment: "Neither a node index nor a code pointer is an address" | `pkg/ui/authority/` |
| Chữ | Blood không tự shape chữ; host làm (CoreText, HarfBuzz/FreeType, DirectWrite). Đo chữ theo kiểu kéo: `draw` xếp các chữ chưa đo vào hàng đợi, host đo giữa hai lượt, `draw` chạy lại tối đa 4 lần | `pkg/ui/text/measure_cache.blood` |
| Hoạt ảnh | lò xo dạng nghiệm đóng: vị trí là hàm thuần của thời gian | `pkg/motion` (2,3k) |
| Theme | màu thiết kế trong OKLCH, mỗi vai trò có dạng 24 bit, 256 màu và 16 màu, nên một theme dùng cho cả GPU và terminal | `pkg/ui/tokens/theme.blood` |
| Kiểm tra thiết kế | lint layout: tương phản thấp, vùng bấm nhỏ, tràn, chồng nhau | `pkg/ui/inspect/layout_lint.blood` |
| Trợ năng | dựng cây vai trò, so với khung trước, gửi phần khác cho host | `pkg/ui/a11y.blood` (1.537) |
| Struct ABI | `@repr(C, nopad) @derive(abi.C, abi.Metal)` sinh khai báo C, MSL, WGSL, HLSL kèm `static_assert` offset | `pkg/abi/shader_decl.blood`, `pkg/ui/gpu/abi.blood` |
| Bộ điều khiển | switch, button, select, slider, dialog, toast, ... là hàm Blood thường | `pkg/ui/kit/` (35 file) |
| Test | `FakeShell`, `OutlineText` (đo chữ cố định), phát lại input | `pkg/ui/inspect/` |

Nền tảng: macOS và iOS (Metal), Linux (wgpu-native trên Vulkan, X11/Wayland), Windows (D3D12, "experimental"), Android (Vulkan), web (WebGPU, lùi về Canvas2D). Terminal là một engine khác (`pkg/tui`, 12,7k dòng, không C), chỉ dùng chung `ui.tokens`. Hai API giống nhau nhưng không là một: `on` của `tui` trả `Action`, của `ui` trả `Cmds`.

Chỗ Blood phải lách: container và `on_input` là closure chạy ngay. Vì closure không lưu được, khi có sự kiện bàn phím engine chạy lại `draw` ở chế độ "probe" để tìm handler (`View.is_probe` trong `step.blood`). Có đúng một callback từ C vào Blood (`blood_ui_live_relayout_cb`) cho lúc kéo đổi kích thước cửa sổ trên macOS/Windows.

**Hợp với Rux không.** Rất hợp, gần như là thiết kế dành cho Rux:

- Không lưu callback: đúng ràng buộc 7. Vòng lặp trả quyền (`Pump`) là một `switch` trong `main`.
- Structure-of-arrays với số nút tối đa: chính là region có `max`. Blood vẫn dùng `Vec` tăng dần; Rux biến nó thành dung lượng cố định và chứng minh được không tràn (hoặc đếm phần bị bỏ, như `canvas` của Blood đếm `dropped`).
- Hành động là dữ liệu (`u32`), không là con trỏ hàm: hợp với enum của Rux.
- `on` thuần: Rux chứng minh được, và kiểm `cost` được cho một khung hình.
- Host là capability: `WindowHost` tương ứng với một `cap` mới hoặc `FFI` với grant trong `rux.toml`.
- Phần không hợp: callback lúc kéo cửa sổ (làm ở host, với khung hình cuối), probe re-draw (không cần nếu handler là dữ liệu), mutex/atomic trong host (để trong C, không vào Rux).
- `doc/rul_v1_1_v1_2_rfc.md` mục 4.1 đã có ý "Thin Native Shell + Verified Rul Core". Blood cho thấy cụ thể ranh giới nên mỏng đến đâu: host chỉ có cửa sổ, input, GPU, shape chữ, trợ năng.

**Rux cần gì.**
- Ngôn ngữ: `Msg` là enum có payload. Hiện giá trị union chỉ sống trong region (U2) và payload chỉ là `i64` (U1). Một hàng đợi message là region union, nên đủ cho bước đầu. Cần `linear struct` (B) cho token nhóm (`open_col`/`end`), vì Rux không có khối closure.
- `f32`: cần cho layout và cho dữ liệu GPU. Hiện `f32` chỉ chuyển sang `f64`.
- Runtime: shared library (M7, RLFX) để host nạp core Rux; hoặc ngược lại, core Rux gọi host qua `extern` (D-N38 cho phép `extern` trong module).
- Stdlib: `packages/ui` gồm `tokens` (theme, độ rộng chữ, bidi), `layout`, `view`, `kit`, `motion`; mỗi phần là module, region riêng tư (D-N7).
- Host: mỗi nền tảng một host C mỏng. Sinh header và struct shader từ khai báo Rux (mục G).

**Đề xuất, theo giai đoạn.**
1. U0. Terminal trước, thuần Rux, không FFI: `view` SoA trong region cố định, layout hai lượt, `draw`/`on`/`Pump`, xuất ra terminal qua `STDIO`. Mục đích là kiểm chứng mô hình với kernel (không tràn, layout không chia 0, `cost` cho một khung) trước khi đụng GPU.
2. U1. Định nghĩa ABI khung hình (`QuadInst`, `TextRun`, ...) bằng struct Rux, sinh header C. Host đầu tiên: web (backend wasm đã có, nhánh `wasm-backend`; host JS với Canvas2D), vì không cần ký code hay driver. Cần quyết định ABI host của wasm (đang mở trong `PLAN.md`, mục W).
3. U2. Host native đầu tiên trên một hệ: Linux với wgpu-native, hoặc macOS với Metal, tuỳ máy bạn dùng.
4. U3. Theme chung GPU và terminal, trợ năng, `kit`.

Không làm: probe re-draw, callback từ C vào Rux, bảng `std.hot` toàn cục có atomic, bốn bộ shader viết tay riêng (xem G).

### E. Model checker cho thiết kế

**Blood làm thế nào.** `pkg/verify` (8,1k dòng code, 17k dòng test). Một mô hình cài `trait Model<S, A>` (`pkg/verify/model.blood:576`): `init`, `actions`, `step(s, a) -> Option<S>` (thuần), `check(s)` cho bất biến. Các bộ máy:

- `space.blood`: duyệt theo chiều rộng, bảng băm trạng thái, kiểm bất biến và deadlock, có `max_states`, `max_depth`.
- `liveness.blood`: `<>P`, `[]<>P`, `<>[]P`, `P ~> Q` với fairness yếu hoặc mạnh, qua SCC Tarjan.
- `linear.blood`: kiểm linearizability (Wing–Gong).
- `conform`/`refine`: chạy lại hệ thống thật theo mọi cạnh đạt được của mô hình.
- Kết quả nói rõ độ mạnh: `Proved`, `Bounded` ("never a proof"), `Sampled`, `Violated` (kèm vết), `Unknown`.

Blood dùng nó để mô hình hoá giao thức của chính runtime (`scheduler_deque_arch_spec_tests.blood`: park, wake, chuyển giao channel) và bắt được các đột biến mất wake, deadlock. Tôi không thấy ghi nhận một lỗi thật nào nó tìm ra; nó là cổng chống hồi quy.

**Hợp với Rux không.** Hợp và bổ sung cho Lean. Lean và kernel chứng minh code; model checker kiểm thiết kế trước khi viết code, và kiểm giao thức nhiều luồng mà kernel không thấy. Duyệt trạng thái là vòng lặp có giới hạn trên một region trạng thái có `max`: đúng kiểu chương trình Rux chứng minh được kết thúc.

**Rux cần gì.** Không đổi ngôn ngữ nếu mô hình là các hàm có tên quy ước, hoặc dùng `trait` (Rux đã có `trait`/`impl`). Trạng thái là bản ghi mã hoá thành `i64` hoặc vài từ trong region. Bảng băm: `stdlib/hashmap.rux`.

**Đề xuất.**
1. V0: `packages/verify` với duyệt chiều rộng, bất biến, deadlock, vết phản ví dụ, và kết quả có độ mạnh như Blood.
2. V1: mô hình đầu tiên là giao thức của chính Rux: channel với futex của `Io.threaded` (D-P1, `rux-io.md` mục 23) và kênh huỷ ẩn D-L5. Đây là phần không có chứng minh nào phủ.
3. V2: liveness với fairness, sau khi V1 có ích.

### F. Tính năng cho agent

**Blood làm thế nào.**
- Skill `skills/blood/SKILL.md` và các trang tham khảo. Test chống lệch: `compiler/drive/skill_drift_tests.blood` ghim mỗi trang vào bảng của chính compiler; khối chữ ký std trong SKILL.md được sinh (`BEGIN GENERATED: guide-std`).
- Giới hạn kích thước tài liệu: `tools/docs-budget.tsv` (AGENTS.md 8.192 byte, SKILL.md 18.000, ...).
- `blood guide [topic]`: thẻ hướng dẫn ngoại tuyến cho 14 chủ đề, mỗi thẻ có giới hạn kích thước.
- Tra code: `blood map --sig/--deps/--outline`, `blood show --callers`. Tài liệu bảo agent hỏi lệnh này thay vì chép danh sách ký hiệu vào Markdown.
- Nhận ra agent (`compiler/drive/scalpel_cli.blood:36`: `CLAUDECODE`, `CODEX_*`, `CURSOR_AGENT`, ...) để in gọn hơn và không tự tải toolchain.
- Chẩn đoán JSON có `schema_version: 1`, mã lỗi dạng chữ, đối số có kiểu và trường `fix` (`compiler/diag/render/json.blood`). Gợi ý dựng từ đối số có kiểu, không đọc lại từ chữ.
- Lỗ có kiểu `?N: Type` và `tools/blood-suggest`: thử tối đa bốn tên cục bộ, giữ tên làm các test liên quan qua.

**Hợp với Rux không.** Hợp; không đụng ngôn ngữ. Rux đã có `rul check --json`, mã RUL-E, server MCP (tools track), và một SKILL.md trên nhánh test. `doc/design/tooling-plan.md` mục 7 đã có luật cho agent.

**Đề xuất.**
- F1 (rẻ, làm ngay): test chống lệch cho SKILL.md và `rux-diagnostics.md`: danh sách từ khoá, thông báo lỗi và chữ ký stdlib được sinh từ `rux.rux` (`words.json` đã là một nguồn), test so sánh. Giới hạn byte cho các trang agent đọc.
- F2: `rul guide TOPIC`, thẻ ngắn in từ binary, cùng nguồn với F1.
- F3: thêm `schema_version` và trường `fix` có cấu trúc vào JSON của `rul check`.
- F4 (sau): lỗ có kiểu. Với Rux, kernel có thể nói nghĩa vụ nào còn thiếu ở lỗ, hữu ích hơn bản Blood.

### G. GPU

**Blood làm thế nào.** Ít hơn quảng cáo:
- GPU thật chỉ nằm trong host UI viết tay: Metal (`mac/shaders.metal.inc`, 1.083 dòng), WGSL (`linux/shaders.wgsl.inc`, 819), HLSL (`win/shaders.hlsl`, 983, DXIL đã biên dịch sẵn và khoá bằng SHA-256), SPIR-V cho Android. Bốn bộ shader viết riêng. Chỉ có shader đồ hoạ; **không có compute shader nào** trong repo.
- `pkg/gpu` (4,6k dòng, không FFI): `service Gpu` có kiểu, mọi handle là `linear`, pass có typestate (`begin_compute` → `end_compute`), fence theo thế hệ, `FrameRing`. **Cài đặt duy nhất là `Gpu.Sim`**, bộ giả lập có chèn lỗi và mất thiết bị. Không có adapter Metal, Vulkan hay D3D.
- `pkg/shader` (9,3k dòng): đọc một tập con WGSL, có bộ thông dịch trên CPU và xuất MSL. Mọi vòng lặp chung một ngân sách 256 lần lặp mỗi fragment (`shaderIterationBudget`, xem `pkg/shader/wgsl_tests.blood:445`), nên shader chắc chắn kết thúc. Không gói nào khác dùng nó.
- Không có suy luận ML trên GPU. `pkg/gguf` chỉ kiểm tra header; `pkg/blas` là BLAS trên CPU.

**Hợp với Rux không.** Ở đây Rux có lợi thế mà Blood không có. Kernel của Rux (`kernel fn`, vòng lặp `@bound`, không đệ quy, chỉ số đã chứng minh trong khoảng, region cột `lane=f64x8`) đúng là thứ chạy được trên GPU: không truy cập ngoài mảng và chắc chắn kết thúc, được chứng minh chứ không cần ngân sách lúc chạy. ISA đã để dành `pol=gpu` và `CAP_GPU_DISPATCH`.

**Rux cần gì.**
- G0: struct ABI sinh từ một nguồn Rux (cho C, WGSL, MSL), kèm assert offset. Dùng chung với D.
- G1: `Gpu` là capability với handle `linear struct` (B) và pass có typestate, theo `pkg/gpu`. Cài đặt đầu tiên là bộ giả lập trên CPU (Tier 0 chạy luôn kernel), sau đó wgpu-native qua FFI, và WebGPU trên web.
- G2: backend sinh WGSL compute từ `kernel fn` có `pol=gpu`. Từ WGSL, wgpu dịch sang Metal/Vulkan/D3D12, nên chỉ cần một đầu ra. Chú ý: WGSL không có `f64`; cần lane `f32` (liên quan `f32` ở D). Đây là backend mới, không là opcode mới.
- G3: shader đồ hoạ của UI viết bằng tập con Rux đó, thay vì bốn bộ viết tay.

**Đề xuất.** Sau U1 của D. G0 làm cùng U1. G2 là việc lớn nhất và có giá trị riêng (tính toán cột của duckdb-pipeline, benchmark Rul vs DuckDB), nhưng cần quyết định về `f32` và về thứ tự với M4 đến M8.

### H. `race`, `all`, `with_timeout`

**Blood làm thế nào.** `compiler/check/conc.blood` (728 dòng) hạ `scope`, `fork`, `all`, `race`, `race_ok`, `with_timeout` thành các phép của `std.tasks.Tasks`. `race`: nhánh nào đổi "từ thắng" từ 0 sang số của nó bằng compare-and-swap thì thắng, huỷ scope, rồi vẫn chờ mọi nhánh. `with_timeout` đua thân hàm với `CancelToken.wait_timeout`. `Task<T,E>` là tuyến tính. Runtime là thread OS với hàng đợi Chase–Lev và atomic (`std/rt/sync.blood`, 11.852 dòng). Blood tự ghi nhận `Semaphore`, `Latch`, `Barrier` không bị đánh thức khi huỷ.

**Hợp với Rux không.** Phần API hợp; phần runtime không (atomic, mutex). Trong Rux, "từ thắng" là một channel: mỗi nhánh gửi kết quả, task cha nhận cái đầu, huỷ các nhánh còn lại qua kênh huỷ ẩn D-L5, rồi `group.await`.

**Rux cần gì.** Không đổi ngôn ngữ. Thêm vào `std.io`: `race(io, f, g)`, `all(io, ...)`, `with_timeout(io, d, f)` trên `Group`, `Future`, `Queue`, `Select` (v1.1). Cần `Select` hoặc một channel chung cho nhiều task gửi.

**Đề xuất.** Làm sau khi `Select` có, và sau khi mô hình V1 (mục E) kiểm xong giao thức huỷ, vì `race` dựa vào huỷ.

### I. Chọn cài đặt `Io` lúc biên dịch, và lớp bọc

Phần test (`provide { MemFs }`, `cap(...)` theo hàm, `Io.sim`) thuộc `rux-test.md` mục 9. Đây là phần còn lại.

**Blood làm thế nào.** `needs { S }` trong chữ ký; `provide { L } { ... }` chọn cài đặt. Không phải effect đại số: không continuation, không tìm handler lúc chạy. Compiler đơn hình hoá: mỗi lựa chọn cài đặt là một bản sao hàm, gọi trực tiếp, không bảng hàm ảo (`compiler/link/instances.blood`, `inst_cfg.blood`). State của cài đặt được truyền như tham số ẩn. Lớp bọc `layer S.Log: S needs { S }` xếp chồng như middleware (log, auth, retry). Chỉ gốc chương trình (`main`, test) được cấp dịch vụ thật của hệ điều hành; hàm phụ không tự tạo được (`provide_host_root`).

**Hợp với Rux không.** Hợp. `Io` của Rux là "a value with a vtable, as in Zig" (`rux-io.md` mục 3), tức gọi qua bảng (`call_table`). Region parameter đã dùng đúng kỹ thuật đơn hình hoá (D-N26: mỗi bộ region một bản sao). Áp cho `Io`: khi cài đặt biết lúc biên dịch, mỗi cài đặt một bản sao, gọi trực tiếp, kernel thấy được thân, và `cost` qua được (hiện `cost` từ chối "a call through a function table", `cost-clauses.md` mục 5).

**Rux cần gì.** Front end: tham số `io: Io` có cài đặt hằng thì sinh bản sao như region parameter. Lớp bọc: một cài đặt `Io` nhận một `Io` khác. Quy tắc gốc: chỉ `entry fn main` tạo được `Io` thật (gần với S9 sẵn có).

**Đề xuất.** Làm sau `rux-test.md` mục 9, để dùng chung cách khai báo.

### J. `@derive` cho JSON và dòng lệnh

**Blood làm thế nào.** Deriver là code Blood thường, chạy lúc biên dịch trên máy ảo BIR (`compiler/eval`), nhận `std.meta.Schema` và trả kế hoạch, dựng code bằng `quote { ... }` (`compiler/derive/drv.blood`; ví dụ ở `std/arena.blood` dòng 11 đến 195). Có derive cho JSON, dòng lệnh, HTTP, SoA.

**Hợp với Rux không.** Hợp nếu code sinh ra được chứng minh như code viết tay. Rux không có thực thi lúc biên dịch; làm một máy ảo cho deriver người dùng là việc lớn.

**Rux cần gì.** Bản nhỏ: vài deriver dựng sẵn trong `rux.rux` (`@derive(Json)` trên `struct` sinh hàm đọc/ghi qua `stdlib/json_tape.rux`; `@derive(Args)` sinh hàm đọc tham số dòng lệnh). Code sinh ra là Rux thường, qua kernel như mọi hàm.

**Đề xuất.** Trung bình. Có ích cho ứng dụng nghiệp vụ (ý viết lại Odoo, đọc cấu hình). Không làm deriver do người dùng viết.

### K. Hot reload

**Blood làm thế nào.** `blood build --dev --emit dylib --state-type app.State`. State sống trong một bảng 65.536 ô toàn tiến trình, handle 64 bit (thẻ ảnh, thế hệ, ô), mỗi ô có thẻ kiểu và layout 128 bit để từ chối handle cũ hoặc sai kiểu (`std/hot.blood`, `std/hot/rt.blood`). `ui.handoff` mã hoá state có phiên bản để mang qua lần nạp lại.

**Hợp với Rux không.** Hợp hơn ở Blood: state của Rux là region, không có con trỏ nào phải sửa. Nạp lại = giữ region, thay code, so digest layout của mọi region; khác thì từ chối hoặc chạy hàm chuyển đổi. Không cần bảng atomic.

**Rux cần gì.** Shared library (M7), một trình chạy giữ region và nạp lại `.so`, digest layout region trong RLFX.

**Đề xuất.** Thấp; sau M7 và sau U1 của D, vì giá trị chính là sửa UI mà không mất state.

### L. Gói thư viện

Blood có 88 gói trong cùng repo. Những gói liên quan đến việc bạn đang làm (duckdb-pipeline, viết lại Odoo):

| Gói Blood | Vì sao đáng có trong Rux | Ghi chú |
|---|---|---|
| `pkg/decimal` | tiền tệ cần số thập phân chính xác; Rux chứng minh được không tràn | ưu tiên nhất cho ứng dụng nghiệp vụ |
| `pkg/csv`, `pkg/parquet`, `pkg/arrow` | nhập dữ liệu cho pipeline | csv trước |
| `pkg/regex` | | Rux làm được regex có chứng minh kết thúc và giới hạn bước, Blood không |
| `pkg/sql/pg` (giao thức Postgres) | Odoo dùng Postgres; duckdb-pipeline nói giao thức Postgres | Blood có cả mô hình pool trong `pkg/verify` |
| `pkg/bsqlite` (SQLite thuần) | Rux đang bọc SQLite bằng FFI | lớn; để sau |

Đề xuất: decimal và csv trước, mỗi gói là một package theo `package-config.md`.

### M. Việc nhỏ đáng lấy

- `blood rewrite --to VER`: chuyển code tự động khi ngôn ngữ đổi (`compiler/rewrite`, khoảng 5k dòng; đổi tên, đổi khả kiến, có schema `Migration`). Rux đang chuyển tay ("There is no converter", `rux-guide.md`). Cần cho B, và cho P5 của `rux-io.md` (bỏ `spawn`/`join`/`chan` khỏi core).
- Ratchet trong CI: các file `tools/*.tsv` chỉ được giảm giới hạn. Rẻ; hợp với các số "same/diff/unsupported" mà `PLAN.md` đang theo dõi.
- Lint có tầng (Correctness, Perf, Style) và `--fix`, cache theo định nghĩa (`compiler/lint/`, khoảng 60 luật). Lint của Rux đang ở tools track; khi làm, lấy cách chia tầng.

## 4. Không nên học

| Ở Blood | Vì sao không |
|---|---|
| `requires`/`ensures` kiểm lúc chạy | Rux chứng minh lúc biên dịch |
| Kiểu có điều kiện chỉ chứng minh với kiểu không dấu, còn lại trap | Rux làm được với mọi kiểu số (mục A) |
| Ownership suy ra từ thân hàm | không module hoá được: sửa thân hàm làm nơi gọi lỗi. Rux giữ hợp đồng tường minh |
| Arena lớn dần không giới hạn (`std/rt/arena.blood`, nối thêm khối 1 MiB) | trái với region có `max`. Arena của Blood chỉ trap khi hệ điều hành hết bộ nhớ |
| Ép kiểu số nguyên quấn âm thầm (`(-4).to_u64()` ra 18446744073709551612), float sang int bão hoà, NaN thành 0 | che lỗi. Rux giữ trap 73 và chứng minh trước |
| Runtime thread OS với Chase–Lev, mutex, atomic | trái D4 |
| Chạy lại `draw` để tìm handler (probe) | chỉ cần vì closure không lưu được; trong Rux handler là dữ liệu |
| Bốn bộ shader viết tay theo backend và 64k dòng host C | chi phí bảo trì lớn nhất của Blood; Rux sinh WGSL từ một nguồn (mục G) |
| Một `CancelToken` dùng chung với danh sách liên kết có khoá | Rux đã có kênh huỷ ẩn (D-L5) |

## 5. Thuộc thread test (`rux-test.md`), chỉ ghi lại

Những thứ đọc được ở Blood mà thuộc phạm vi của thread test. Tôi không lập kế hoạch cho chúng ở đây.

- Chọn test cần chạy theo đồ thị đạt được ngược, và cache kết quả qua: `compiler/drive/test_run/reach_cache.blood`, `verdicts.blood` (khoá gồm digest của toàn bộ phần code test đi qua, không bao giờ cache thất bại).
- Fuzz so sánh giữa các backend và giữa build ấm với build lạnh: `tools/diff-fuzz` (sinh chương trình đúng kiểu có seed, so máy ảo, LLVM dev, LLVM release, x64; thu nhỏ bằng ddmin). Rux có Tier 0, x64, aarch64, wasm, nên rất hợp; đồng thời là cách kiểm cache ở mục C.
- Mô hình trong `pkg/verify` cũng có test theo tính chất và test so sánh; phần đó thuộc thread test, phần duyệt trạng thái là mục E.

## 6. Thứ tự đề xuất

| Đợt | Mục | Cổng |
|---|---|---|
| 1 | A, B (`mut`/`move` ở chỗ gọi, `linear struct`), F1 | mỗi luật một test phải bị từ chối và một test phải qua; `check_rux.sh` không đổi số trên code cũ (hoặc chỉ cảnh báo) |
| 2 | C | build ấm và lạnh cho cùng kết quả trên toàn bộ `rux/tests`; đo thời gian `rulc` trước và sau trên `rux.rux` |
| 3 | E (V0, V1), M (`rul rewrite`) | mô hình channel/futex và kênh huỷ: mỗi đột biến đã biết cho `Violated` |
| 4 | D (U0 terminal), F2, F3 | một app checklist nhỏ chạy trong terminal, mọi nghĩa vụ chứng minh được, `cost` cho một khung |
| 5 | D (U1 web), G0, H, I | cùng app chạy trên web; struct ABI sinh ra khớp offset |
| 6 | D (U2 native), G1, G2, J | kernel `pol=gpu` cho cùng kết quả trên GPU và Tier 0 |
| sau | K, L, G3 | |

Đợt 1 đến 3 không phụ thuộc M4 đến M8 của `PLAN.md`. Đợt 5 trở đi cần quyết định ABI host của wasm và M7 (shared library).

### 6.1. Đã làm

| Mục | Đã có | Chưa có |
|---|---|---|
| A | `type NAME = T where E` cho tham số, kết quả, `let`, `var` (kiểm sau mỗi lần gán), tham số của `worker fn`; `NAME::check(x)`; dùng từ module khác (`lib::NAME`); chứng minh lúc biên dịch | phần tử region, trường struct (cần kernel giữ bất biến của region, tức là đổi phần được tin) |
| B | `mut`/`move` ở chỗ gọi (thiếu `mut` chỉ cảnh báo, ghi sai là lỗi); `linear struct` dùng đúng một lần | `linear struct` trong region hoặc trường; nguồn của compiler vẫn thiếu `mut` vì seed chưa đọc được cú pháp này |
| C | `rulc` cache theo nội dung: kernel chấp nhận (theo mã băm của kernel và nghĩa vụ), nghĩa vụ cả chương trình (theo mã băm mọi file nguồn); `rux/check_proof_cache.sh` | cache theo chữ ký từng hàm |
| D | U0: `packages/ui` trên terminal, `examples/checklist`, `cost` của một khung được chứng minh. U1: cùng app chạy trong trình duyệt (`examples/checklist/web`: wasm, host JS, canvas); `rux/check_ui.sh` | ABI khung hình riêng (quad, text run, header C) chờ struct ABI của G0; canvas và worker chưa được thử trên trình duyệt thật; U2 (native), U3 (theme, trợ năng, `kit`) |
| E | `packages/verify` (V0), liveness (V2), hai mô hình V1 trong `packages/verify/models`; `rux/check_verify.sh`. Một phát hiện ở runtime: futex tỉnh giả có thể làm thoát 75 sai (đã sửa, xem README) | |
| F | F1: `doc/design/rux-diagnostics.md`, `rux-stdlib.md` được sinh, `rux/check_docs.sh`. F2: `rul guide TOPIC`. F3: `rul check [--json] x.rux`, `schema_version`, trường `fix`. F4: lỗ có kiểu `?NAME: T` (i64, u8, bool, f64): chương trình bị từ chối, thông báo kèm tên đang dùng được và các điều kiện kernel không chứng minh được | thử tên cục bộ để gợi ý (như `blood-suggest`) |
| G | | do phiên "rux cleanup" giữ (`gpu.md`, N8), không làm ở đây |
| H | | `race`, `all`, `with_timeout`: cần builtin nhận tên hàm (như `io_async`) và đồng hồ hẹn giờ, chưa có |
| I | | chờ `rux-test.md` mục 9 (`cap(...)` theo hàm, `Io.sim`), chưa làm |
| J | `@derive(Json)` trên `struct`: `NAME::check_json`, `from_json`, `to_json` qua `stdlib/json_tape.rux`; mã sinh ra là Rux thường, qua kernel; `rux/check_derive.sh` | `@derive(Args)`; trường `bool`, `f64` đơn lẻ (giá trị record chưa đọc được); dùng struct có derive của module khác làm trường |
| K | | hot reload, để sau M7 |
| L | `packages/decimal`, `csv`, `regex`, `pg` (chỉ thông điệp giao thức, chưa có SCRAM/MD5); `rux/check_libs.sh` | bsqlite, parquet, arrow |
| M | `rul rewrite [--check] FILE...` (`rux/check_rewrite.sh`); `rux/check_ratchet.sh`: giới hạn byte trong `tools/docs/budget.tsv` chỉ được giảm | lint có tầng (thuộc tools track); part của module (D-N42) |

**C khác đề xuất.** Cache theo chữ ký từng hàm chưa an toàn: bộ sinh nghĩa vụ đọc thân hàm được gọi (`ob_ens_names`, `ob_len_flags`) và đánh số toàn cục, nên chỉ so chữ ký sẽ nhận lại chứng minh đã cũ. Muốn làm thì trước hết nơi gọi chỉ được dựa vào chữ ký. Trên chính `rux.rux`, `rulc` báo `NOT VERIFIED` (hết chỗ của lát chứng minh, có từ trước) nên cache không áp dụng.

**Hai lỗi có sẵn đã vá trong lúc làm.** `spawn`, `io_async` và các chỗ khởi chạy `worker fn` khác không chứng minh `requires` của nó (chỉ kiểm lúc chạy). Backend wasm ghi sai độ dài section khi mã từ 16 KiB, nên module không nạp được.

**Giới hạn đã thấy.** Sau một `if` có gán lại, kernel không còn biết gì về biến (cả `requires` lẫn kiểu có điều kiện đều vậy), nên phải kiểm lại hoặc viết thành hàm.

## 7. Quyết định

Chưa có câu trả lời, nên dùng mặc định (đổi được):

1. Thứ tự: làm đợt 1 đến 3 trước UI/GPU.
2. Mục B: bản đầu chỉ cảnh báo khi thiếu `mut`, chưa bắt buộc; kèm `rul rewrite` để chuyển code cũ.
3. UI: terminal trước, rồi web (wasm, host JS, canvas), native sau cùng. Khung hình đi qua ranh giới dưới dạng byte của terminal cho tới khi có struct ABI.
4. GPU/`f32`: không làm ở đây (mục G).
5. Mục A: từ khoá `where`; điều kiện không được gọi hàm (kể cả ghost).
6. Mục J: `[u8; N]` là chuỗi (tối đa N byte, không có NUL); khoá thừa được bỏ qua, khoá thiếu bị từ chối; đọc dữ liệu từ ngoài thì gọi `check_json` trước `from_json`.
7. Mục F4: cú pháp `?NAME: T`; không build ra chương trình khi còn lỗ.

## 8. Chưa đọc hoặc chưa kiểm chứng

- Các host C/Objective-C/Java/JS lớn của `pkg/ui` (`metal_mac.m`, `shell_*`, `d3d12_win.c`, Android, `render.js`): chỉ đọc phần đầu và cấu trúc.
- `pkg/ui/routing/` (18k dòng), `compiler/query/wave.blood`, thân `compiler/prove/domain/walk.blood`, máy ảo `compiler/eval/interp*`: đọc lướt.
- Không build, không chạy gì của Blood: tốc độ 0,2 giây, kích thước wasm, số test là lời trong repo.
- Phần đọc chi tiết do ba lượt đọc song song làm; các điểm quyết định (kiểm lúc chạy của `requires`, không SMT, giới hạn kiểu không dấu, `Gpu.Sim` là cài đặt duy nhất, ngân sách vòng lặp shader, `linear struct` cho handle GPU và nhóm UI, phát hiện agent) đã được đối chiếu lại trực tiếp với source.
