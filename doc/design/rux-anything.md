# Kế hoạch: skill `rux-anything`, chuyển dần một codebase bất kỳ sang Rux

Trạng thái: PLANNED (2026-12-28), skill chưa có; hai pilot B1 và B3 đã có code (2027-01-02, mục 5). Mục N2 của `doc/design/master-plan.md`. Viết trên `develop` tại `2b9af35`.

Yêu cầu của chủ dự án: một skill tên `rux-anything` để chuyển codebase của dự án bất kỳ sang Rux, theo cách của `rust-anything`: tìm đoạn code cũ dễ làm chậm app nhất, thay dần bằng code mới, có gate kiểm đầu ra (binary hoặc test case) ở mỗi bước, rồi mới thay hết.

## 1. `rust-anything` làm thế nào (đọc ngày 2026-12-28)

Nguồn: README của https://github.com/erkamyaman/rust-anything, https://rustanything.ai/llms.txt và trang "the loop" của tài liệu đó. Chỉ đọc tài liệu, không cài, không chạy.

Một vòng lặp cho mỗi đơn vị (unit), chạy lần lượt:

1. `worth-it` / `go`: chạy workload thật một lần, phân loại cả lần chạy và từng hàm.
2. `profile`: chạy dưới profiler của ngôn ngữ gốc, xếp hạng hàm theo thời gian bao gồm (inclusive). Đánh dấu code đã là native và thời gian chờ I/O, vì port không làm chúng nhanh hơn. Hàm dưới 5% thời gian, hoặc cả lần chạy dưới 100 ms, thì không khuyên port.
3. `analyze`: chia unit, thứ tự port, rủi ro (kèm `file:line`), API công khai; mỗi unit có trạng thái `ready`, `caution`, `keep`, `blocked`.
4. `bridge`: sinh crate Rust với binding (PyO3, napi-rs hoặc WebAssembly cho Node) và stub `port.rs`. Bên gọi giữ nguyên API: wrapper sinh ra đổi giá trị và lỗi qua lại.
5. `record`: chạy code gốc trên ca biên sinh ra và input của người dùng, ghi kết quả và lỗi của mỗi lời gọi (`cases.jsonl`, có `args_after` và `stdout`; `recorded-from.json` ghi lệnh, runtime, múi giờ, locale).
6. Port: agent viết `port.rs`.
7. `diff`: chạy lại mọi ca đã ghi trên bản port, liệt kê chỗ khác.
8. `bench`: đo cả hai bên trên cùng các ca.
9. `shadow`: chạy cả hai trong production, trả kết quả của bản gốc, báo chỗ khác.
10. `gate`: fmt, clippy, test, kiểm `unsafe`, hành vi, input giữ lại (held-out: input ngẫu nhiên mới và biến thể một chỗ của ca đã ghi), giới hạn kích thước, và chống gian lận (port chép đáp án đã ghi vào code bị từ chối; ca "canary" đổi đáp án phải bị báo là khác). Gate qua chỉ có nghĩa là các kiểm tra đã cấu hình qua, và nó in ra những gì **không** được kiểm.
11. `enable` / `disable`: bật bản port cho mọi bên gọi, và tắt lại được.

Cả app: `analyze --whole-app`, `app record`, `app front-door` (Rust giữ điểm vào), từng unit một, rồi `app lift` thành một app Rust thuần, kiểm bằng replay. Hai cảnh báo của họ: hàm nhỏ gọi qua lại nhiều lần thường **chậm hơn** sau khi port (chi phí qua ranh giới); với Go họ không khuyên port từng hàm.

## 2. Khác biệt của Rux cần tính tới

- Rux không có con trỏ heap, không closure, không callback lưu lại; bộ nhớ là region có `max` cố định (`learn-from-blood.md` mục 2). Code dựa trên đồ thị con trỏ tự do, cấp phát không giới hạn hoặc callback sẽ là `keep` hoặc phải viết lại cấu trúc dữ liệu (bảng chỉ số trong region).
- Mọi chỉ số, phép chia, `requires` phải được chứng minh. Port không chỉ phải cho cùng kết quả mà còn phải **qua kernel**: đó là gate mà `rust-anything` không có, và là lý do để dùng Rux.
- Lỗi từ bên ngoài là `SysResult` (`error-handling.md`), không phải exception: wrapper phải đổi `Err` thành cách báo lỗi của ngôn ngữ gốc.
- Ranh giới có sẵn hôm nay:
  - Gọi C từ Rux: `extern` và FFI (`cap FFI`, `FfiBuf`), như `packages/sqlite`.
  - Gọi Rux từ C: thư viện chia sẻ `--shared` với `@c_export` và header C (`rux/tests/shared`, M7). Hàm export nhận `i64` và buffer: `buf_ro(slot)` chỉ đọc, `buf_mut(slot)` chạy trên bản sao riêng và chép trả khi hàm về không trap (xem `memsafe-complete.md`).
  - Qua process: chương trình Rux đọc stdin, ghi stdout. Chạy được hôm nay, cô lập hoàn toàn, nhưng mỗi lời gọi tốn một lần đi qua pipe.

## 3. Thiết kế skill

Vị trí: `.agents/skills/rux-anything/` (cạnh skill `rul` đã có), gồm `SKILL.md` (quy trình cho agent), `scripts/` (các bước dưới đây, viết bằng shell và Rux, không cần npm hay cargo), `templates/` (wrapper cho từng ngôn ngữ gốc). Không phải một dịch vụ: mọi bước là lệnh chạy local, kết quả là file trong thư mục `.rux-anything/` của dự án đích.

| Bước | Lệnh | Làm gì | Đầu ra |
|---|---|---|---|
| A0 | `rxa worth-it -- CMD` | chạy workload thật, đo tổng thời gian, thời gian CPU so với thời gian chờ | `report/worth-it.md`: có nên port không |
| A1 | `rxa profile -- CMD` | profiler của ngôn ngữ gốc (C: `perf record -g`; Python: cProfile; Node: `--cpu-prof`), xếp hạng theo thời gian bao gồm, ngưỡng 5% như `rust-anything` | `profile.json`, danh sách điểm nóng |
| A2 | `rxa analyze` | chia unit theo hàm hoặc file; với mỗi unit: API, cấu trúc dữ liệu, cấp phát, callback, I/O; trạng thái `ready` / `caution` / `keep` / `blocked` kèm lý do theo mục 2 | `units.md` |
| A3 | `rxa bridge UNIT` | sinh wrapper giữ nguyên API của bên gọi, theo một trong ba cách ở mục 2; với C là một file `.c` thay thân hàm gốc bằng lời gọi sang `.so` của Rux | `bridge/UNIT/` |
| A4 | `rxa record UNIT` | bọc hàm gốc, ghi mỗi lời gọi: input, output, buffer sau lời gọi, lỗi, stdout; cộng ca biên sinh ra | `cases/UNIT.jsonl`, `recorded-from.json` |
| A5 | port | agent viết `rux/UNIT.rux` với `requires`/`ensures`, khối `test` lấy từ một phần ca đã ghi | |
| A6 | `rxa diff UNIT` | chạy lại mọi ca đã ghi qua bridge | danh sách khác biệt |
| A7 | `rxa bench UNIT` | đo hai bên trên cùng ca, median và p95 từ mẫu thô, cùng máy, có khoá benchmark (mục 5) | `bench/UNIT.json` |
| A8 | `rxa gate UNIT` | gate ở mục 4 | qua hoặc không, và danh sách **chưa kiểm** |
| A9 | `rxa enable UNIT` / `disable` | một cờ build (C: macro; script: biến môi trường) chọn bản gốc hay bản Rux | |
| A10 | `rxa app ...` | khi hết unit nóng: Rux giữ điểm vào, phần còn lại của bản gốc thành `keep` hoặc được port tiếp; cuối cùng là chương trình Rux thuần | |

Thứ tự port: điểm nóng theo A1, unit `ready` trước `caution`; trong cùng mức thì unit ít bên gọi và ít lời gọi qua ranh giới trước (cảnh báo hàm nhỏ của mục 1).

## 4. Gate của một unit

Một unit chỉ được bật (A9) khi mọi dòng sau qua:

1. **Hành vi:** mọi ca đã ghi cho cùng kết quả (byte của output và buffer, mã lỗi). Ca của bản ghi cũ hơn code gốc thì gate từ chối (như `recorded-from.json` của họ).
2. **Input giữ lại:** input ngẫu nhiên mới và biến thể một chỗ của ca đã ghi, chạy trên cả hai bên. Phần sinh input dùng property test X1 của `rux-test.md` khi nó có; trước đó dùng bộ sinh của skill.
3. **Chống gian lận:** port chứa hằng lấy từ đáp án đã ghi bị từ chối; ca canary với đáp án bị đổi phải bị báo là khác.
4. **Chứng minh:** `ruxc` mặc định, không `--allow-unverified`, không `--dev`. Mọi `requires` của hàm export được bridge kiểm trước khi gọi (dữ liệu từ ngôn ngữ gốc là lớp B, `crash-proof-plan.md` mục 1.1).
5. **Test của dự án gốc:** toàn bộ test có sẵn của dự án đích chạy với unit bật, không mất test nào.
6. **Tốc độ:** unit không chậm hơn bản gốc quá ngưỡng (mặc định: không chậm hơn), và cả workload của A0 không chậm hơn. Nếu chậm hơn thì unit không được bật, ghi lý do (thường là chi phí qua ranh giới).
7. **Báo cáo:** in ra những gì chưa được kiểm (đường lỗi không ca nào chạm tới, ghi file không so được).

## 5. Các bước làm skill

| Bước | Việc | Gate | Phụ thuộc |
|---|---|---|---|
| B0 | Đọc kỹ `SKILL.md` của `rust-anything` (chỉ đọc, xem giấy phép MIT/Apache trước khi lấy ý), ghi lại chỗ khác | tài liệu này cập nhật | |
| B1 | Bridge qua process và qua `@c_export` với tham số `i64`; A0 đến A9 cho dự án C | port thử một hàm thuần số (ví dụ `crc32` của zlib) qua cả hai đường, gate ở mục 4 qua | N3 giai đoạn A (đo) |
| B2 | Tham số buffer cho `@c_export`: C đưa con trỏ và độ dài, Rux thấy một region chỉ đọc hoặc ghi có độ dài đã biết, không giữ lại sau lời gọi | test đỏ: một hàm export đọc buffer 1 MiB; đọc ngoài độ dài bị từ chối lúc compile; gọi từ `harness.c` | thay đổi ngôn ngữ, cần chủ dự án duyệt (D-RA2) |
| B3 | Pilot thật: một thư viện C nhỏ có output so byte được (đề xuất zlib hoặc lz4, xem `rewrite-oss.md`) | A0 đến A9 cho 3 unit nóng nhất; gate qua | B1, B2 |
| B4 | Ngôn ngữ gốc thứ hai (Python qua `ctypes` gọi `.so`; hoặc TypeScript qua wasm từ backend wasm) | một dự án nhỏ | B3; wasm cần W1, W3 của `rux-site.md` |
| B5 | `rxa app` cho cả app | pilot B3 thành chương trình Rux thuần, kiểm bằng replay | B3 |

**B1, phần đã làm (2027-01-02):** `examples/crc32` qua cả hai đường (`@c_export` và process), so với zlib trên 65 input ngẫu nhiên qua thư viện và 12 qua chương trình (`rux/check_anything.sh`). Chương trình được chứng minh. Thư viện `--shared` chưa sinh được nghĩa vụ nên phải build bằng `--allow-unverified` và giữ kiểm tra lúc chạy, nên mục 4 ý 4 chưa đạt. Tốc độ: 1 MB mất khoảng 3 ms, zlib 0,2 ms, nên mục 4 ý 6 chưa đạt. Chưa có: A0 đến A9 dạng skill, ca canary, ghi và phát lại.

**B3, phần đã làm (2027-01-02):** pilot thứ hai, `examples/lz4`: giải nén block LZ4 (`LZ4_decompress_safe`). Bộ giải mã là module `lz4.block` (build với `--lib=examples`), dùng chung cho thư viện `--shared` và chương trình. So từng byte với liblz4 1.9.4 (`rux/check_anything.sh`): 3158 block hợp lệ phải cho đúng byte, và 110000 block hỏng hoặc sinh sát biên phải được nhận hay từ chối đúng như bản gốc. Chương trình được chứng minh. Một chỗ khác, cố ý: offset 0 (định dạng cấm, liblz4 chép byte rác) bị từ chối.

Điều pilot này dạy, cần cho A4 và A6:
- "Đầu ra giống nhau" gồm cả việc từ chối cùng input. Fuzz đột biến từ block hợp lệ không đủ: 30000 ca đầu không thấy lỗi nào, trong khi bộ sinh dựng block sát biên thì thấy 327 chỗ khác (giới hạn độ dài match sai một đơn vị). A4 cần bộ sinh theo cấu trúc của định dạng.
- Ba đường của liblz4 (vòng nhanh, đường tắt, đường kiểm đủ) kiểm quy tắc cuối block khác nhau, nên bản port phải giữ cả ba.
- Module không nhận được region chỉ đọc của `@c_export`: hàm có tham số region yêu cầu region `owned`, còn `buf_ro` là `leased`. Thư viện phải chép input trước (tốn thêm một lượt chép).
- `@bound` tối đa 1000000, nên vòng lặp theo độ dài input phải bỏ `@bound` và cần `DIVERGE`.
- Tốc độ: 4 MB mất khoảng 14 ms (gồm chép input và output), liblz4 4,5 ms, nên mục 4 ý 6 chưa đạt. Thư viện vẫn build bằng `--allow-unverified` (mục 4 ý 4 chưa đạt).

Chưa có: A0 đến A2 (đo và chọn unit nóng), ca canary, ghi và phát lại, unit thứ hai và thứ ba của cùng thư viện.

## 6. Quyết định cho chủ dự án

| Nr | Câu hỏi | Lựa chọn | Đề xuất |
|---|---|---|---|
| D-RA1 | Ngôn ngữ gốc đầu tiên | C; Python; TypeScript | C: N4 là sqlite, và C gọi `.so` không cần lớp phụ |
| D-RA2 | Tham số buffer cho `@c_export` (B2) | (a) thêm vào ngôn ngữ như mô tả; (b) chỉ dùng bridge qua process | (a): thiếu nó thì sqlite không port được từng hàm (mỗi lời gọi qua pipe quá đắt) |
| D-RA3 | Skill ở đâu | `.agents/skills/rux-anything/` trong repo này; repo riêng | trong repo này cho đến khi ổn, vì nó đổi cùng với compiler |
| D-RA4 | Có lấy code của `rust-anything` không | chỉ lấy ý; lấy code (MIT/Apache) | chỉ lấy ý: công cụ của họ viết cho Rust, ranh giới và gate của Rux khác |
