# Kế hoạch: một khái niệm bộ nhớ tên `arena`, thư viện cột `ArrowIPC`, và tính song song trên mọi kiểu số

Trạng thái: PLANNED (2026-12-28). Mục N7 của `doc/design/master-plan.md`. Chưa làm gì. Viết trên `develop` tại `2b9af35`.

Quyết định của chủ dự án (2026-12-28):
1. Đổi hết thành `arena`: chỉ còn một khái niệm vùng nhớ. Từ khoá `region` của Rux đổi thành `arena`, và `arena` cột của ISA v0.4 gộp vào đó.
2. Thêm vào thư viện một kiểu lưu struct theo cột, theo chuẩn Apache Arrow (định dạng cột và IPC), tên là `ArrowIPC`.
3. Hỗ trợ tính song song (vector) trên các kiểu còn lại để tăng tốc.

## 1. Hiện trạng

| Thứ | Ở đâu | Ghi chú |
|---|---|---|
| `arena` của ISA (Rul v0.4) | `doc/rul_isa_card_v1.md`: dòng `arena <id> len=<N> lane=f64x8 ...`, opcode `ArenaInput`, `ArenaMutate`; proof `BlockSig` theo dõi phiên bản của arena | cột `f64` cho pipeline dữ liệu, đường SIMD |
| `region` | ISA v1 (`RegionNew` 0x60 đến `RegionDrop` 0x69, `RegionColumn` 0x6A, `RegionColumnStore` 0x6B) và từ khoá của Rux | mảng có kiểu, trạng thái sở hữu, chỉ số được kernel chứng minh. `RegionColumn` đã chạy SIMD trên region trong `kernel fn` |
| `Arena<T>` | `stdlib/rux/arena.rux` | thư viện cấp phát chuỗi có thẻ và dồn kho, nằm trong một region (giống `FixedBufferAllocator` của Zig) |
| Lane | `type_lane` là một byte trong khung 16 byte: 4 bit cao là kiểu (`0x1` F64, `0x2` I64, `0x3` mask, `0x5` U8), 4 bit thấp là độ rộng (`0x1` vô hướng, `0x4`, `0x8`) (`doc/rul_spec_v1.md`) | vector chỉ có `f64x4`, `f64x8` và mask; số nguyên chỉ vô hướng |

Đếm ngày 2026-12-28 trên `2b9af35`: từ `region` (nguyên từ) xuất hiện 24.438 lần trong 1.786 file `.rux`, và 1.013 lần trong các file `.md`. Từ `Arena` xuất hiện 199 lần trong `.rux` (thư viện chuỗi, test của nó, `vfy` và `rl_reader` cho arena của ISA).

## 2. Phần R: một khái niệm, tên `arena`

### 2.1 Cái gì đổi, cái gì không

- **Ngôn ngữ Rux:** từ khoá `region` thành `arena`; mọi tên có `region` trong builtin và thông báo lỗi đổi theo (`new`, `grow`, `drop` giữ tên).
- **Văn bản của ISA (`.rul`) và tài liệu:** tên opcode `RegionNew` ... `RegionColumnStore` thành `ArenaNew` ... `ArenaColumnStore`; dòng khai báo `region` của `.rul` thành `arena`. **Số opcode và định dạng nhị phân `.rl` không đổi**, nên mọi file `.rl` cũ vẫn đúng và ISA v1 vẫn đóng băng về byte.
- **Arena cột của v0.4 gộp vào:** trong Rux chỉ còn một khai báo, `arena NAME: f64 ... lane f64x8` cho cột; phép SIMD đi qua `ArenaColumn`/`ArenaColumnStore` (tức `RegionColumn` hôm nay) trong `kernel fn`. Opcode cũ `ArenaInput`/`ArenaMutate` và dòng `arena <id> len=...` của `.rul` v0.4: front end Rux không sinh chúng nữa; verifier và backend vẫn nhận ảnh `.rl` cũ có chúng (tương thích của ISA v1). Hai cú pháp `.rul` cùng bắt đầu bằng `arena` nên assembler phân biệt bằng dạng của dòng (`arena <số> len=` là dạng cũ).
- **Thư viện chuỗi `Arena<T>` đổi tên** để không trùng với từ khoá: đề xuất `TextPool<T>`, module `textpool` (`textpool::push`, `textpool::compact`). Mọi chỗ trong N5 (`error-handling.md` mục 12) nói `arena::push` là thư viện này.

### 2.2 Cách đổi

Đổi bằng công cụ, không sửa tay, không dùng `sed` trên cả cây (từ `region` còn nằm trong tên biến, chuỗi và chú thích):

| Bước | Việc | Gate |
|---|---|---|
| R1 | Đổi tên thư viện: `Arena<T>` thành `TextPool<T>`, `stdlib/rux/arena.rux` thành `stdlib/rux/textpool.rux`, mọi nơi gọi | mọi chương trình cho cùng byte `.rl` (chỉ đổi tên hàm thì tên ký hiệu đổi, nên so output chạy và so `.rl` sau khi bỏ bảng tên) |
| R2 | Front end nhận **cả hai** từ khoá: `arena` là từ mới, `region` vẫn nhận và in cảnh báo; assembler nhận cả `Region*` và `Arena*` trong `.rul` | `.rl` giống byte giữa `region` và `arena` trên mọi test |
| R3 | Seed mới cho front end (`rux/seed-rux/`), vì nguồn compiler sắp dùng `arena` | bootstrap stage 2 bằng stage 3 |
| R4 | `rul rewrite --arena`: compiler đọc từng file và in lại với từ khoá mới (như `--add-mut` đã làm, theo token nên không đụng tên biến hay chuỗi); chạy trên toàn cây, kể cả Zig oracle (`rux/oracle/zig`), editor (`tools/editors/words.json`), golden; tài liệu `.md` đổi bằng script có danh sách duyệt tay | mọi `.rl` giống byte trước và sau; mọi gate của `gates.md` cho cùng số; `check_editor`, `check_docs` qua |
| R5 | Sau một khoảng (D-R2): `region` trở thành lỗi compile có gợi ý | test đỏ `err_region_keyword` |

R1 đến R4 là một bước **dừng mọi việc khác** (stop-the-world): chạm vào gần như mọi file, nên chỉ một agent làm, và không nhánh nào khác đang mở khi nó merge. Vị trí trong roadmap: ngay sau khi các nhánh đang chờ (master-plan-issues, Zig oracle port, kế hoạch này) đã merge, **trước** mọi việc của hàng đợi front end (N5 `try` và các việc sau), để không việc nào phải đổi tên hai lần. Một nhánh nào còn mở lúc đó thì chạy `rul rewrite --arena` trên nhánh đó trước khi rebase.

## 3. Phần V: lane vector cho mọi kiểu số

### 3.1 Mục tiêu

Phép vector trên `arena` cột trong `kernel fn` cho các kiểu: `i8`, `i16`, `i32`, `i64`, `u8`, `u16`, `u32`, `u64`, `f16`, `f32` (cùng `f64` đã có), và mask tương ứng. Phục vụ ba việc: tính toán trên `ArrowIPC` (mục 4), `f32` cho GPU (`learn-from-blood.md` mục G: WGSL không có `f64`), và cột số nguyên của duckdb-pipeline (hash, join, lọc).

### 3.2 Thiết kế đề xuất

- **Mã hoá:** 4 bit kiểu còn trống 11 giá trị (`0x4`, `0x6` đến `0xF`), đủ cho 8 kiểu mới. 4 bit độ rộng hôm nay là số lane thật (1, 4, 8), nên không viết được 16, 32, 64: đổi thành **mã** độ rộng, giữ nguyên ba mã cũ (`0x1`, `0x4`, `0x8`) và thêm mã mới (ví dụ `0x9` = 16 lane, `0xA` = 32, `0xB` = 64). Ảnh `.rl` cũ không đổi nghĩa.
- **Độ rộng logic cố định 64 byte:** mỗi vector là 512 bit như `f64x8` hôm nay: `i64x8`, `u64x8`, `i32x16`, `u32x16`, `f32x16`, `i16x32`, `u16x32`, `f16x32`, `i8x64`, `u8x64`. Backend tự chia: AVX2 hai thanh ghi, NEON và wasm SIMD128 bốn thanh ghi, AVX-512 một. 64 byte cũng là căn lề Arrow khuyên dùng (mục 4).
- **Mask** của vector `xN` là N bit, chính là dạng bitmap hợp lệ của Arrow: một phép lọc lấy thẳng bitmap của Arrow làm mask.
- **Phiên bản:** ISA v1 có trường `minor` (`minor = 1` cho RLFX). Lane mới là profile `minor = 2`: verifier từ chối lane mới trong ảnh `minor` 0 hoặc 1. ISA v1 không đổi cho chương trình cũ.
- **Tràn số nguyên (luật chứng minh):** phép `+`, `-`, `*` thường trên lane hẹp phải được chứng minh không tràn, dựa vào kiểu có điều kiện của phần tử (`type Small = i32 where 0 <= x && x < 1048576`, mục A của `learn-from-blood.md`); thêm phép tường minh `wrapping_add`, `sat_add`, ... không cần chứng minh. Chia số nguyên vector: cùng luật với 72.
- **`f16`:** bước đầu chỉ là kiểu lưu trữ: đổi sang `f32`, tính bằng `f32`, đổi lại; phép tính `f16` thật để sau (x86 chỉ có với AVX-512 FP16).

### 3.3 Các bước

| Bước | Việc | Gate | Agent |
|---|---|---|---|
| V0 | Tài liệu thiết kế ISA `minor = 2`: bảng mã, ngữ nghĩa từng phép trên từng kiểu (tràn, chia, NaN, làm tròn), cập nhật `rul_spec_v1.md` và thẻ ISA; cùng lần đó: kiểu số của bộ tăng tốc và phép ma trận (`gpu-types.md`, `gpu-matrix.md`) | chủ dự án duyệt (đổi ISA) | 1 |
| V1 | Tier 0 (bộ thông dịch tham chiếu), verifier, front end (`kernel fn` với lane mới), luật chứng minh tràn; kiểu đầu tiên: `i64x8`, `i32x16`, `f32x16` | mỗi phép một test, kết quả Tier 0 khớp bản C viết tay; chương trình cũ cho cùng byte | 1 (hàng đợi front end, rồi `vfy`) |
| V2 | x64 cho các kiểu của V1 | Tier 0 và native cho cùng kết quả trên chương trình sinh ngẫu nhiên (fuzz giữa backend) | 1 (hàng đợi backend, sau N3 C2) |
| V3 | aarch64 và wasm SIMD128 cho các kiểu của V1 | như V2 | 2 song song, mỗi backend một agent |
| V4 | các kiểu còn lại: `u8x64`/`i8x64` (chuỗi, bitmap), rồi 16 bit, `u32`, `u64`, `f16` lưu trữ, và `bf16`; các kiểu riêng của bộ tăng tốc (`fp8e4m3`, `fp8e5m2`, `i4` để lưu, chế độ `tf32`, phép `mma` nhiều độ chính xác) theo `gpu-types.md` mục 10 | như V1 đến V3 | V1 lặp lại cho từng nhóm; backend song song như V3 |
| V5 | backend GPU (G2 của `learn-from-blood.md`) dùng `f32`, `i32`, `u32` | | sau |

Thứ tự kiểu đề xuất: `i64` và `f32` trước (cột số nguyên của duckdb-pipeline và nhu cầu GPU), `i32` cùng đợt (cùng kích thước thanh ghi với `f32`), rồi `u8`/`i8` (chuỗi và bitmap của Arrow), rồi phần còn lại.

## 4. Phần A: thư viện `ArrowIPC`

### 4.1 Arrow nói gì (đọc ngày 2026-12-28, https://arrow.apache.org/docs/format/Columnar.html)

- Bộ nhớ cấp ở địa chỉ căn 8 hoặc 64 byte, đệm tới bội của 8 hoặc 64; trang khuyên dùng 64.
- Bitmap hợp lệ: bit j cho ô j, 1 là có giá trị, đánh số từ bit thấp (LSB). Mảng không có null được bỏ bitmap.
- Độ dài và số null là số nguyên 64 bit có dấu; khuyên giữ dưới 2^31 - 1 phần tử mỗi mảng, lớn hơn thì chia khúc.
- Kiểu cỡ cố định; binary và utf8 có bộ đệm offset 32 bit cộng bộ đệm dữ liệu (biến thể "large" dùng offset 64 bit); list, fixed-size list, struct (mảng con theo trường, bitmap riêng), union, dictionary, run-end, view.
- IPC: mỗi message bắt đầu bằng `0xFFFFFFFF`, độ dài metadata 32 bit little-endian, metadata là một `Message` Flatbuffers đệm tới 8 byte, rồi phần thân; cả message là bội của 8. Định dạng stream: Schema, rồi DictionaryBatch và RecordBatch, kết thúc tuỳ chọn bằng `0xFFFFFFFF 0x00000000`. Định dạng file: mở và đóng bằng `ARROW1`, ở giữa là stream, footer chứa schema và vị trí các block, rồi độ dài footer (int32) và `ARROW1`. Mặc định little-endian. Nén tuỳ chọn: LZ4 frame hoặc ZSTD, mỗi bộ đệm nén có độ dài gốc 64 bit ở đầu.

### 4.2 Thiết kế đề xuất

- `ArrowIPC<S>` với `S` là một struct Rux: mỗi trường là một `arena` cột riêng của lane tương ứng (struct of arrays), căn và đệm 64 byte; trường có thể null có thêm một `arena` bitmap; trường chuỗi có hai `arena` (offset `i32` và byte). Dung lượng tối đa là hằng (như mọi `arena`), nên thêm dòng khi đầy trả `Err(ENOMEM)` theo N5.
- Hàm: `append` (một dòng), `col` (lấy cột để tính trong `kernel fn`), `write_stream`, `write_file`, `read_stream`, `read_file`.
- Đọc file IPC là dữ liệu từ bên ngoài (lớp B): mọi offset, độ dài, số dòng đọc từ file đều phải qua kiểm tra trước khi dùng làm chỉ số, và kernel chứng minh điều đó. Một trình đọc Arrow **được chứng minh không đọc ngoài bộ đệm** là điểm khác biệt đáng đưa lên trang N1.
- Flatbuffers: viết một bộ đọc và ghi tối thiểu bằng Rux chỉ cho các bảng Arrow cần (`Message`, `Schema`, `Field`, `RecordBatch`, `Footer`, ...), không làm bộ sinh code chung.
- Tính toán: tổng, min/max, lọc, so sánh trên cột, dùng bitmap hợp lệ làm mask; nhanh lên khi V1 đến V3 có lane cho kiểu đó, trước đó chạy vô hướng.

**Bản 1 gồm:** kiểu số `int8` đến `int64`, `uint8` đến `uint64`, `float16` (chỉ lưu), `float32`, `float64`, `bool` (bitmap), `utf8` và `binary` (offset 32 bit), `fixed_size_binary`, bitmap hợp lệ; một struct phẳng là một RecordBatch; định dạng stream và file; không nén; chỉ little-endian.
**Để sau:** list, large\*, dictionary, view, run-end, union, kiểu thời gian và decimal, nén LZ4 (dùng lại port lz4 của N4 hoặc N6) và ZSTD, struct lồng nhau.

### 4.3 Gate

- **Khứ hồi với pyarrow:** (a) Rux ghi file và stream, pyarrow đọc và so với bảng mong đợi; (b) pyarrow ghi (mọi kiểu của bản 1, có null, không null, mảng rỗng, chuỗi rỗng, nhiều batch), Rux đọc, tính tổng hoặc in, rồi ghi lại, pyarrow đọc bản ghi lại và so bằng `Table.equals`.
- **File mẫu chính thức:** bộ file tích hợp của dự án Arrow (repo `arrow-testing`; cần kiểm lại tên thư mục và phiên bản) cho các kiểu của bản 1.
- **Không crash trên file hỏng:** fuzz file IPC (cắt ngắn, sửa offset, sửa độ dài), Rux phải trả lỗi, không trap.
- **Tốc độ:** đọc, tổng một cột, lọc, so với pyarrow (Arrow C++) trên cùng file và cùng máy, dưới khoá đo.
- **Tương tác với duckdb-pipeline:** DuckDB đọc và ghi được Arrow, nên một bảng đi Rux → Arrow → DuckDB và ngược lại là một test thật.

`pyarrow` là công cụ cài trên máy chạy gate; cài trên máy của chủ dự án cần chủ dự án đồng ý.

| Bước | Việc | Agent | Phụ thuộc |
|---|---|---|---|
| A1 | bố cục bộ nhớ, `append`, `col`, bitmap, tính vô hướng | 1 | R |
| A2 | Flatbuffers tối thiểu, đọc và ghi IPC stream và file | 1, song song với A1 | R |
| A3 | gate khứ hồi pyarrow, file mẫu, fuzz | 1 | A1, A2 |
| A4 | tính bằng lane vector | 1 | A3, V2 |

## 5. Thứ tự và agent

- **R** (đổi tên): 1 agent, dừng mọi việc khác, ngay sau khi các nhánh đang chờ đã merge, trước hàng đợi front end.
- **V0** (thiết kế ISA): 1 agent, đợt 1, song song với việc khác (chỉ tài liệu).
- **A1, A2**: 2 agent song song, đợt 1, sau R (chỉ thêm file mới trong `stdlib`).
- **V1**: hàng đợi front end, đợt 2 (sau `try` và các việc front end đợt 1).
- **V2**: hàng đợi backend, sau N3 C2 (cấp phát thanh ghi); hai việc cùng sửa `x6/`, không chạy cùng lúc.
- **V3, V4 backend**: 2 agent song song (aarch64, wasm), cùng chỗ với N3 C4, nên ghép: mỗi agent một backend, làm cả C4 và V3 cho backend đó.
- **A3** đợt 2, **A4** sau V2.

## 6. Quyết định cho chủ dự án

| Nr | Câu hỏi | Lựa chọn | Đề xuất |
|---|---|---|---|
| D-R1 | Tên mới của thư viện chuỗi `Arena<T>` | `TextPool<T>`; `StrPool<T>`; `Strings<T>` | `TextPool<T>`: nó giữ các thẻ `Text<T>` |
| D-R2 | Bao lâu thì `region` thành lỗi | ngay khi đổi xong; sau một bản phát hành; giữ mãi như tên phụ | ngay sau R4 trong repo này (mọi code đã đổi); chỉ giữ lâu hơn nếu có người dùng ngoài |
| D-R3 | Tên opcode trong văn bản `.rul` | đổi `Region*` thành `Arena*`; giữ `Region*` | đổi, để chỉ còn một từ; số opcode không đổi |
| D-R4 | Opcode cũ `ArenaInput`/`ArenaMutate` của v0.4 | giữ cho ảnh cũ (front end không sinh); bỏ hẳn | giữ cho ảnh cũ: bỏ hẳn là đổi ISA đóng băng |
| D-V1 | Độ rộng vector | cố định 64 byte (`i32x16`, `u8x64`, ...); nhiều độ rộng | 64 byte: một quy tắc cho mọi kiểu, trùng căn lề của Arrow, backend tự chia |
| D-V2 | Tràn số nguyên trên lane hẹp | phải chứng minh không tràn, cộng phép `wrapping_`/`sat_` tường minh; luôn quấn (wrap) | chứng minh cộng phép tường minh: đúng tinh thần không crash và không âm thầm sai |
| D-V3 | Kiểu đầu tiên | `i64`, `i32`, `f32`; khác | `i64`, `i32`, `f32` |
| D-V4 | `f16` | chỉ lưu trước; tính thật ngay | chỉ lưu trước |
| D-AW1 | Phạm vi bản 1 của `ArrowIPC` | như mục 4.2; rộng hơn | như 4.2 |
| D-AW2 | Tên | `ArrowIPC` (chủ dự án chọn) | giữ; module `arrow` trong `stdlib` |
