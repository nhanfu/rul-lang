# S độc lập với Rux: đề xuất sửa spec

Trạng thái: **đề xuất, chờ chọn** (mục 8). Chưa sửa `doc/s/LANGUAGE.md` hay `rux/s/`.
Căn cứ: `doc/s/` trên `develop` (44dc958) và `rux/s/` trên `claude/s-plan` (f21ac4a), ngày 1/1/2027.

## 1. Mục tiêu

S là ngôn ngữ trung gian giữa người và AI: người đọc và duyệt được, AI viết được, compile ra Rux, Python,
TypeScript hay ngôn ngữ khác, và **cho cùng một hành vi** ở mọi đích. Rux chỉ là một đích.

Một câu để kiểm: *một người đọc file `.sp` có đoán được chương trình làm gì mà không cần biết đích không?*
Hôm nay câu trả lời là chưa.

## 2. S đang dính Rux ở đâu

### 2.1 Trong `LANGUAGE.md`

| Chỗ | Đang viết | Vấn đề | Sửa thành |
|---|---|---|---|
| Standard library, đoạn "Decisions of the compiler" | `strings.*` đếm byte; pool text cố định; exit 60; `int(t)`, `read_line` chỉ dùng trong `let ... else` | Quyết định của trình dịch Rux nằm trong spec ngôn ngữ | Nghĩa của text, `int`, optional vào lõi; kích thước pool, mã thoát vào hồ sơ Rux |
| Meaning, "No `max`" | "Today's Rux arenas are fixed size" | Giới hạn của Rux | Lõi: "hết tài nguyên là fault `limit`"; con số vào hồ sơ đích |
| Meaning, "Loops and recursion" | "compiler adds what Rux needs" | Nói về `DIVERGE` | Bỏ khỏi lõi |
| `extern` | `from c`, `from process`, `from rux` viết ngay trong file | File `.sp` bị khóa vào một đích | `.sp` chỉ giữ hợp đồng; `from` sang file binding (mục 5) |
| `tune` | "is proved like any code" | Chỉ Rux có bộ chứng minh | Lõi đòi "cùng kết quả"; chứng minh là yêu cầu của hồ sơ Rux |
| Types, `int` | không nói rộng bao nhiêu, chỉ "overflow stops" | Python không tràn, JS mất độ chính xác | `int` là số nguyên 64 bit có dấu, tràn là fault |
| `/`, `%` | không nói | Python làm tròn xuống, Rux/C/Go/Java làm tròn về 0 | Lõi chốt: làm tròn về 0 |
| `endpoint`, `role`, `allow`, `every`, `rewrite` | cùng tầng với lõi | Cần web, auth, db; không phải đích nào cũng có | Tách sang lớp "app", tùy chọn |
| `use name from "path"` | đường dẫn | Nghĩa tùy đích | `use` chỉ nạp module S hoặc module chuẩn; thư viện đích đi qua binding |

### 2.2 Chỗ spec im lặng, mỗi đích sẽ tự hiểu một kiểu

- Gán list và map là chép hay chia sẻ (spec chỉ nói record được chép).
- Thứ tự duyệt `keys(m)`, `values(m)` (bản Rux: thứ tự thêm vào).
- Thứ tự tính biểu thức, `and`/`or` có chạy vế phải không.
- `match` thiếu case thì sao.
- In `bool`, in `float`, in record.
- `parts.from(1)` dùng trong ví dụ nhưng không có trong danh sách thư viện.
- `for each ... in parallel` được phép cho kết quả khác chạy tuần tự không.

### 2.3 Đo thử trên bản Rux hiện tại

Chạy `sp emit` rồi build bằng `ruxc` (f21ac4a):

| Thử | Spec nói | Thực tế |
|---|---|---|
| `9223372036854775807 + 1` (hằng và qua hàm) | dừng, báo dòng | **không dừng**, in `-0`, exit 0 |
| `4000000000 * 4000000000` | dừng, báo dòng | in `-2446744073709551616`, exit 0 |
| `1 / 0` | spec không nói | exit 63, không có thông báo dòng |
| `-7 / 2`, `-7 % 2` | spec không nói | `-3`, `-1` |
| `strings.char_at("Nhân", 2)` (đọc từ stdin) | một ký tự | một byte `0xC3`, chuỗi hỏng |
| literal có chữ ngoài ASCII | text bất kỳ | bị từ chối |

Hai dòng đầu là lỗi đúng-sai của đích Rux, cần sửa dù có chọn đề xuất này hay không.

## 3. Kiến trúc đề xuất

```
file.sp  ──► front end (đọc, kiểm tên, kiểu, changes) ──► IR (JSON, có kiểu, có số dòng)
                                                            ├─► backend rux
                                                            ├─► backend python
                                                            ├─► backend typescript
                                                            └─► interpreter tham chiếu (oracle)
```

Ba tầng tài liệu:

1. **Lõi** (`doc/s/LANGUAGE.md`): nghĩa của mọi chương trình, không nhắc tới đích nào.
2. **Hồ sơ đích** (`doc/s/targets/rux.md`, `python.md`, `ts.md`): ánh xạ kiểu, giới hạn, bảo đảm thêm,
   những gì đích chưa hỗ trợ. Đích **được** từ chối (báo dòng), **không được** chạy khác nghĩa.
3. **Lớp app** (`doc/s/app.md`): `endpoint`, `role`, `allow`, `every`, `rewrite`.

Front end giữ nguyên bằng Rux (`rux/s/sp`) và thêm lệnh `sp ir`. Người dùng đích Python chỉ cần file chạy
`sp`, không cần biết Rux. Phần "từ chối vì Rux chưa viết được" phải nằm ở backend rux, không ở front end.

## 4. Lõi: nghĩa không phụ thuộc đích

### 4.1 Giá trị

- `int`: 64 bit có dấu. Mọi phép tính vượt miền là fault `overflow`. `/` làm tròn về 0, `%` mang dấu số bị
  chia; chia cho 0 là fault `divide_by_zero`.
- `money`: số xu, miền như `int`. Chỉ `+`, `-`, so sánh, `money * int`. Không bao giờ qua số thực.
- `bool`: in ra `true` / `false`.
- `float`: IEEE-754 64 bit. Bản lõi đầu chỉ truyền vào/ra `extern` và so sánh; chưa in, chưa literal.
- `text`: dãy code point Unicode, vào/ra bằng UTF-8, không tự chuẩn hóa. `length`, `char_at`, `slice` đếm
  code point. `==` so từng code point. Không định nghĩa thứ tự.
- record, variant, list, map: **giá trị**. Gán và truyền tham số là chép. Chỉ tham số có trong `changes` của
  action mới ghi ngược về người gọi. (Backend được tối ưu không chép khi không ai nhận ra khác biệt.)
- map duyệt theo thứ tự thêm khóa.

### 4.2 Thực thi

- Tính từ trái sang phải; `and`, `or` chỉ chạy vế phải khi cần.
- `match` phải đủ case hoặc có `else`, nếu không là lỗi compile.
- Action là nguyên tử: `reject`, `ensure` sai hoặc lỗi lan lên thì không có gì được ghi.
- `for each ... in parallel`: kết quả phải giống chạy tuần tự; đích được phép chạy tuần tự.

### 4.3 Lỗi và fault

**Error** (`reject`, `require`, `ensure ... else`, `Full`) là giá trị, bắt bằng `try`, như hiện nay.

**Fault** là lỗi của chương trình, không bắt được, luôn báo `line N: <loại>`. Lõi chỉ định nghĩa loại và
dòng; điểm vào dòng lệnh đổi ra mã thoát. Khi dùng như thư viện (module Python, TS), fault là exception
`SpecFault(kind, line)`.

| Loại | Mã thoát |
|---|---|
| `overflow`, `divide_by_zero` | 59 (mới) |
| `limit` | 60 |
| `index`, `missing_key`, `text_range` | 61 |
| `unhandled` | 62 |
| `invariant`, `check` | 63 |

`return n` trong `main` nhận 0..58. (`text_range` hiện là 60, đổi sang 61 cho cùng nhóm.)

### 4.4 Tài nguyên

`max` khai trong `.sp` là luật của chương trình và giống nhau ở mọi đích (vượt thì `Full`). Không khai
`max` thì lõi chỉ hứa mức sàn mà đích nào cũng phải chịu được; vượt sàn đích được dừng với `limit`. Sàn đề
xuất đúng bằng bản Rux hôm nay: 1024 phần tử mỗi list, 1024 khóa mỗi map, 16 KiB text tổng cộng.

## 5. `extern`: hợp đồng ở `.sp`, cách gọi ở binding

Trước:

```
extern function risk_score(user: User) -> float
    from process "python3 risk.py"
    reject Unavailable
    timeout 2 seconds
    ensure result >= 0 and result <= 1
```

Sau, trong `risk.sp` (đọc và duyệt được, không phụ thuộc đích):

```
extern function risk_score(user: User) -> float
    reject Unavailable
    timeout 2 seconds
    ensure result >= 0 and result <= 1
```

Trong `risk.bind`:

```
target any
    bind risk_score from process "python3 risk.py"
target python
    bind risk_score from python "risk:score"
```

- `from process` (JSON từng dòng) là cầu nối chung cho mọi đích. `from python`, `from npm`, `from rux`,
  `from c` là cầu nối riêng.
- Thiếu binding cho đích đang build là lỗi compile, báo tên hàm.
- Đích Rux hiện chưa viết được `from process`, nên với Rux đây là việc phải làm thêm.
- `ensure` của extern sai vẫn cho `Unavailable`, như hiện nay.

## 6. `ai` và `tune` khi có nhiều đích

### `ai`: điền bằng S, một lần cho mọi đích

AI không viết Python hay Rux vào lỗ trống. AI viết **câu lệnh S** (phần lõi, và `ai do` chỉ được ghi vào
`changes` đã khai). Kết quả lưu ở `file.fill.sp`, khóa theo chữ ký đơn vị, câu prompt, `using` và các kiểu
liên quan; đổi một trong số đó thì phải điền lại.

Được gì: người duyệt đúng một bản, mọi đích chạy cùng một thuật toán, và front end kiểm được kiểu lẫn
quyền ghi như code người viết. Mất gì: lỗ trống cần thư viện riêng của đích thì không điền được, phải khai
thành `extern`.

Đề xuất thêm: đơn vị có `ai` mà không có `example` hay `ensure` thì compiler cảnh báo. Vẫn giữ: không gọi
model lúc chạy, lỗ chưa điền là lỗi compile.

### `tune`: tối ưu riêng từng đích

Bản tham chiếu là code sinh từ các câu lệnh. Bản tune được viết bằng ngôn ngữ đích, lưu theo đích, chỉ giữ
khi (1) cho cùng kết quả, error, fault và ghi trên ví dụ lẫn input ngẫu nhiên, (2) đo nhanh hơn trên đích
đó, (3) qua được yêu cầu của hồ sơ (Rux: phải chứng minh được). Không có AI thì build từ bản tham chiếu.

## 7. Mỗi đích đáp ứng lõi thế nào, và kiểm tuân thủ

| Lõi | Python | TypeScript | Rux |
|---|---|---|---|
| `int` 64 bit, fault khi tràn | `int` + kiểm miền sau mỗi phép | `bigint` + kiểm miền | `i64` + **phải thêm kiểm tràn** (Rux không tự kiểm) |
| `/`, `%` về 0 | helper (toán tử `//` làm tròn xuống) | `bigint` đã đúng | đã đúng, thêm kiểm chia 0 |
| `text` code point | `str` đã đúng | dùng `Array.from`, không dùng `.length` | **phải thêm giải mã UTF-8** |
| `int(t)` | parser riêng (`int()` nhận cả `" +1_000"`) | parser riêng | bỏ ngoại lệ với giá trị `int` nhỏ nhất |
| `split` sep rỗng cho 1 phần | helper (`str.split("")` ném lỗi) | helper | đã đúng |
| record, list, map là giá trị | dataclass, `list`, `dict` + chép khi có thể bị sửa | object, `Array`, `Map` + chép | struct và mảng cố định, đã đúng |
| action nguyên tử | làm trên bản chép, gán lại khi thành công | như Python | struct `Out_`, đã có |
| fault | exception `SpecFault` | exception `SpecFault` | thông báo + mã thoát |
| đệ quy sâu | nâng `recursionlimit`, hết thì `limit` | bắt `RangeError` thành `limit` | như hiện nay |
| bảo đảm thêm | không | không (kiểu TS chỉ là phụ) | chứng minh an toàn bộ nhớ |

**Kiểm tuân thủ** (`doc/s/conformance/`):

1. Mỗi ca: `.sp`, stdin, stdout mong đợi, mã thoát, loại fault và dòng. Khởi đầu từ
   `rux/s/tests/run/` và `rux/s/tests/doc/`.
2. Một interpreter tham chiếu nhỏ bằng Python chạy trực tiếp trên IR, viết cho dễ đọc chứ không cho nhanh.
   Đây là định nghĩa chạy được của lõi.
3. Differential test: sinh input ngẫu nhiên theo kiểu, `check`, `max`; so interpreter với từng backend.
4. Một đích chỉ được ghi "hỗ trợ S" khi qua hết bộ ca, trừ ca nằm trong danh sách từ chối của hồ sơ nó.

## 8. Cần bạn chọn

| # | Câu hỏi | Đề xuất | Phương án khác |
|---|---|---|---|
| D1 | `int` | 64 bit, tràn là fault | Số lớn tùy ý (Rux không làm được dễ); hoặc tùy đích (mất tính giống nhau) |
| D2 | Đơn vị của `text` | code point | byte UTF-8 (Rux dễ, người đọc dễ nhầm) |
| D3 | Đích thứ hai và thứ ba | Python trước, TypeScript sau | Go (nhẹ phần số, khó phần thứ tự map) |
| D4 | `from` của `extern` | tách sang `.bind` | giữ `from process` ngay trong `.sp` vì đích nào cũng chạy được |
| D5 | `ai` điền bằng gì | bằng S, một lần | mỗi đích một bản bằng ngôn ngữ đích |
| D6 | Front end | giữ bằng Rux, thêm `sp ir` | viết lại bằng Python để bỏ hẳn toolchain Rux: tốn thêm khoảng 3.000 dòng và phải chuyển cả backend rux |
| D7 | `endpoint`, `role`, ... | tách sang `app.md`, làm sau | giữ trong lõi |

## 9. Lộ trình

Mỗi bước có cổng kiểm; đúng trước, tối ưu sau.

0. Sửa tràn số ở đích Rux (không phụ thuộc D1..D7, miễn là vẫn hứa "overflow dừng").
1. Sau khi nhánh đang làm nốt S được merge: tách `LANGUAGE.md` thành lõi, hồ sơ Rux, lớp app. Chỉ sửa tài liệu.
2. Bộ ca tuân thủ + interpreter tham chiếu. Cổng: interpreter và backend rux khớp trên mọi ca nhỏ.
3. `sp ir`; chuyển các từ chối đặc thù Rux xuống backend. Cổng: test hiện có không đổi.
4. Backend Python. Cổng: qua bộ ca, rồi differential test trên input lớn dần.
5. File `.bind` cho `extern`, rồi điền `ai` bằng S.
6. Backend TypeScript.
7. `tune` theo đích; lớp app.

## 10. Việc người khác đã làm

- **Dafny** compile một nguồn ra C#, Go, Python, Java, JavaScript. Kiểm thử ngẫu nhiên vẫn tìm được 24 lỗi
  compiler chưa ai biết, trong đó 9 lỗi chạy khác nghĩa nguồn
  ([Donaldson và cộng sự, ICST 2024](https://www.doc.ic.ac.uk/~afd/papers/2024/ICST.pdf)). Bài học: nhiều
  đích thì phải có bộ tuân thủ và differential test.
- **Dafny làm ngôn ngữ trung gian cho AI** rồi compile ra Python: giải được 77% HumanEval so với 86% khi
  sinh Python trực tiếp, và Python sinh ra không tự nhiên
  ([Li, Zetzsche, Somayyajula 2025](https://web3.arxiv.org/pdf/2501.06283)). Bài học: ngôn ngữ trung gian
  phải dễ cho model viết, và đo điều đó chứ đừng giả định.
- **Anka**, DSL nhỏ cho pipeline dữ liệu: model chưa học vẫn viết đúng cú pháp 99,9%, đúng bài 95,8% so với
  91,2% của Python, trên benchmark nhỏ do tác giả dựng ([arXiv 2512.23214](https://arxiv.org/html/2512.23214v1)).
- **Haxe** để hành vi tràn số cho nền đích quyết định
  ([manual](https://haxe.org/manual/types-overflow.html)). S không nên đi đường này.
- **CEL** coi tràn số nguyên là lỗi ở mọi bản cài
  ([spec](https://github.com/google/cel-spec/blob/master/doc/langdef.md)).
- **Cedar** giữ một mô hình chạy được bằng Lean và so ngẫu nhiên với bản Rust chạy thật
  ([How We Built Cedar](https://arxiv.org/html/2407.01688v1)). Mục 7 mượn cách này.
