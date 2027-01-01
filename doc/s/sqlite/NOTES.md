# Viết thử SQLite bằng S: có dễ dùng không

Spec theo mã nguồn sqlite/sqlite 3.56.0. Không cần chạy được; để review. Đọc từ [sqlite.sp](sqlite.sp):

| File | Nội dung |
| --- | --- |
| [types.sp](types.sp) | giá trị, kiểu cột, mã hoá bản ghi |
| [expressions.sp](expressions.sp) | biểu thức, logic ba trị, so sánh |
| [parsing.sp](parsing.sp) | tách từ, cây lệnh |
| [schema.sp](schema.sp) | bảng, index, ràng buộc |
| [paging.sp](paging.sp) | khoá, journal, commit, rollback |
| [trees.sp](trees.sp) | trang và cây |
| [selects.sp](selects.sp) | join, gộp nhóm, sắp xếp |
| [statements.sp](statements.sp) | chạy câu lệnh, transaction, INSERT, UPDATE, DELETE |
| [bytecode.sp](bytecode.sp) | bytecode (phần minh hoạ) |

Có: CREATE/DROP TABLE và INDEX, INSERT, UPDATE, DELETE, SELECT (inner, left, cross join; GROUP BY, HAVING, hàm
gộp; DISTINCT, ORDER BY, LIMIT), biểu thức, NOT NULL, UNIQUE, CHECK, transaction, pager, khung B-tree và một đoạn
VDBE. Chưa có: subquery, UNION, window function, view, trigger, khoá ngoại, WAL, VACUUM, ANALYZE, phần mở rộng.

## Kết luận

Phần **luật nghiệp vụ** dễ viết và dễ đọc: ràng buộc khi INSERT, 5 cách xử lý hàng trùng, các trạng thái của
pager, thứ tự ghi journal. Phần **thuật toán** (văn phạm, varint, chia trang B-tree, phát lại journal) gói thành
50 chỗ `ai`, mỗi chỗ một câu. Phần **bảo đảm đúng** thì S còn yếu: xem 5 điểm đầu dưới đây.

## Không dùng vòng lặp

Không còn `while` hay `for each` dạng khối. Thay bằng `[e for x in xs where c]`, `first x in xs where c`, `&`,
`range`, `dedup`, và `lệnh for x in xs` khi chỉ cần làm một việc cho từng phần tử. Các cách viết này mới thêm vào
bộ đọc và trình kiểm (xem [LANGUAGE.md](../LANGUAGE.md)), trình biên dịch chưa làm được.

Hai cái giá khi đọc và khi transpile:

- Chỗ bước sau phụ thuộc bước trước thành đệ quy: `tokens_from`, `seek`, `random_free`, `join_each`,
  `insert_all`, `update_all`. AI transpile nên đổi lại thành vòng lặp, không thì dữ liệu lớn làm tràn stack.
  `insert_all` và `update_all` dài hơn bản dùng vòng lặp.
- Vài chỗ thành O(n²): `largest`, `extreme`, gom nhóm trong `make_groups`.

## Nên xem khi review

- `expressions.sp`: Null trong so sánh, AND, OR, và phép tính.
- `schema.sp` `prepare_row`, `place_row`, `update_row`: ràng buộc, OrReplace, UPDATE đổi rowid.
- `paging.sp`: các `invariant` của `Pager` và thứ tự journal, sync, ghi file.
- `statements.sp` `end_dml`, `update_all`: OrFail, OrRollback, sửa hàng không gặp lại hàng vừa sửa.
- `selects.sp`: LEFT JOIN, câu gộp không có hàng nào, Null trong ORDER BY, thứ tự các bước của `select_rows`.
- Các chỗ `ai`: câu mô tả đã đủ để AI viết đúng chưa.

## Chỗ khó dùng, xếp theo mức đáng sửa

1. **`changes` không tính việc ghi qua action được gọi.** Người review dựa vào `changes` để biết action sửa gì,
   nhưng trình kiểm vẫn cho qua đoạn này, và chạy ra `r.m = 1`:

       action inner(r: R)
           changes r.m
           set r.m = 1

       action outer(r: R)
           changes r.n          # thiếu r.m, không bị báo
           set r.n = 1
           try inner(r)

   Trình kiểm cũng chỉ so tên gốc: `changes box.seen` vẫn cho ghi `box.other`.

2. **`invariant` không nhắc được giá trị liệt kê.** `invariant state != WriterDbmod or ...` bị báo
   `unknown name WriterDbmod`, nên 4 trong 5 luật an toàn của `Pager` chưa kiểm được. Spec vẫn giữ cả 5.
   (Lỗi khiến lệnh `holes` dừng với `too many holes` khi gặp `all x in xs` đã sửa.)
3. **"Làm hết hoặc không làm gì" chỉ đúng với biến trong S.** `extern` đã ghi file thì không hoàn lại, nên
   rollback phải tự viết.
4. **Không nói được một số luật.** "Cell trong trang tăng dần theo rowid", "read_record(make_record(v)) == v"
   (function chưa có `ensure`), "mất phần journal chưa sync thì rollback vẫn đúng".
5. **Giữ một phần kết quả (OrFail) không tự nhiên.** Phải bắt lỗi, làm trên bản sao rồi gán lại.
6. **`use` chưa nối được các file `.sp`.** Trình kiểm coi `use x from "y.sp"` là thư viện ngoài và không đọc file
   đó, nên `check.sh` phải nối các file lại rồi mới kiểm.
7. **Trình biên dịch chưa làm được kiểu đệ quy** (`Expr` chứa `Expr`): đọc và kiểm tên thì qua.
8. **Thư viện còn thiếu:** không có hàm sắp xếp, không chèn được vào giữa danh sách, không có `upper`, `max`;
   tràn số nguyên là dừng chương trình, nên luật "tràn thì tính bằng Real" phải để AI.
9. **Lặt vặt:** không có `set x = try ...`, không có số âm (phải viết `0 - 128`), không có `return` trống,
   không viết được văn phạm, `reject` phải đứng trước mọi lần ghi.

## Đã kiểm gì

- `sh doc/s/sqlite/check.sh`: đọc được từng file; nối lại thì qua trình kiểm tên và `changes`, sau khi bỏ 4
  `invariant` ở điểm 2.
- Chưa biên dịch được, và logic chưa được chạy thử, nên hãy coi nó là bản nháp. Việc bỏ vòng lặp được đối chiếu
  bằng cách đọc lại so với bản cũ, không có test chạy.
