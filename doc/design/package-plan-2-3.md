# Package, giai đoạn 2 và 3: kế hoạch

Trạng thái: giai đoạn 2 (mục 1, L1 đến L3) đã làm (D-P124, 2027-01-02); giai đoạn 3 PLANNED. Nền là `package-config.md` (mục 0 và các quyết định 1 đến 9 ở mục 5) và
`plan-history.md` 1.4. Giai đoạn 1 đã ở `develop` (gate `rux/check_package.sh`). Các quyết định ghi ở mục 4 là do trợ lý chọn
thay chủ dự án trong đợt 2027-01-02 và đổi được.

## 1. Giai đoạn 2: khoá nội dung package (`rux.lock`)

Chưa có registry (quyết định 4), nên giai đoạn 2 chỉ làm hai việc cho package `path`: ghi lại nội dung đã được xem xét, và từ
chối khi nội dung đổi mà chưa ai ghi lại.

### 1.1 File `rux.lock`

Nằm cạnh `rux.toml`, cùng tập con TOML mà manifest đã đọc:

```
version = 1

[package.greet]
path = "pkgs/greet"
caps = ["STDIO"]
files = ["package.toml", "greet.rux"]
sha256 = ["<64 chữ số hex>", "<64 chữ số hex>"]
```

`files` là hai file mà compiler đọc trong thư mục của package: `package.toml`, rồi `NAME.rux` (giai đoạn 1 không cho package có
nhiều file hơn). Package theo thứ tự trong `rux.toml`. Compiler kiểm bằng cách tạo lại cả văn bản rồi so từng byte, nên không ai
sửa tay file này (một chú thích thêm vào cũng làm build từ chối). Một dependency khai báo mà chương trình không `use` vẫn được khoá.

### 1.2 Hành vi

| Tình huống | Kết quả |
|---|---|
| không có `rux.lock`, mọi dependency là `path` | biên dịch như giai đoạn 1 (quyết định 3: tuỳ chọn) |
| có `rux.lock`, băm khớp | biên dịch, byte ra không đổi |
| một file đổi, thêm hoặc mất | lỗi, chỉ ra package và file, gợi ý `rul lock` |
| package có `caps` khác trong lock | lỗi riêng, in quyền cũ và mới (một lần xem xét quyền, quyết định 6) |
| lock có package không còn trong manifest | lỗi |

`rul lock` ghi lại file. Lệnh build không bao giờ tự ghi (quyết định 6: build không nâng quyền).

### 1.3 Các bước, mỗi bước một gate

| Bước | Việc | Gate |
|---|---|---|
| L1 | SHA-256 trong compiler (`rx/sha.rux`), có chứng minh chỉ số | test vector của FIPS 180-4, so với `sha256sum` trên mọi file của `rux/tests/package` |
| L2 | đọc `rux.lock` và kiểm | `check_package.sh` thêm các tình huống của bảng 1.2, mỗi lỗi một thư mục |
| L3 | `rul lock` | ghi hai lần liền cho cùng byte; build ngay sau `rul lock` không lỗi |

### 1.4 Artifact

Artifact dạng nhị phân (object và metadata) hoãn: chưa có bên nào tải nó (chưa có registry, chưa có launcher). Khi giai đoạn 3
cần, artifact là file nhị phân của package cộng đúng nội dung `[package.NAME]` của lock.

## 2. Giai đoạn 3: `isolation = "process"`

Chỉ bắt đầu khi có một nhu cầu thật (một package có FFI cần chạy tách).

| Bước | Việc | Gate |
|---|---|---|
| P1 | launcher đặt bộ lọc seccomp từ `caps` của `root` (level 1), cho chương trình một process | chương trình gọi syscall ngoài `caps` qua thư viện C bị kernel giết; chương trình trong `caps` chạy như cũ |
| P2 | shim sinh từ danh sách `extern`: package chạy ở process con, dữ liệu qua pipe theo kiểu của chữ ký | cùng stdout và mã thoát như `inprocess` trên mọi test package |
| P3 | mỗi process con một bộ lọc riêng và giới hạn bộ nhớ | package không có `NET` không mở được socket |
| P4 | level 2: mount namespace cho `fs.*`, network namespace và proxy cho `net.allow` | đọc ngoài `fs.read` trả lỗi |

P1 độc lập với giai đoạn 2. P2 trở đi cần quy định định dạng pipe trước (một tài liệu riêng).

## 3. Không làm

Khoảng phiên bản, registry, binary tải sẵn, package dùng package (cần quy tắc quyền riêng), chuyển `packages/http`, `tls`,
`sqlite`, `ws_frame` (chủ dự án đã quyết giữ là linked unit).

## 4. Quyết định thay chủ dự án

| Mã | Quyết định | Vì sao | Cách khác |
|---|---|---|---|
| D-PK1 | giai đoạn 2 bắt đầu bằng lock, artifact nhị phân hoãn | lock có ích ngay cho package `path`; artifact chưa có bên dùng | làm object trước |
| D-PK2 | băm từng file, không băm cả thư mục | lỗi chỉ ra được file đổi; file không được đọc (README) không làm vỡ build | một băm cho cả cây |
| D-PK3 | `caps` ghi trong lock | đổi quyền phải thấy được trong diff của lock | chỉ dựa vào băm của `package.toml` |
| D-PK4 | chỉ `rul lock` ghi lock | build không được tự chấp nhận nội dung mới | tự ghi khi chưa có |
| D-PK5 | giai đoạn 3 bắt đầu từ bộ lọc một process (P1) | bảo vệ được ngay cả chương trình không có package | làm tách process trước |
