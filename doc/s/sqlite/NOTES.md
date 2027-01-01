# Viết thử SQLite bằng S: có dễ dùng không

Spec: [sqlite.sp](sqlite.sp), theo mã nguồn sqlite/sqlite 3.56.0. Không cần chạy được; để review.

Có: CREATE/DROP TABLE và INDEX, INSERT, UPDATE, DELETE, SELECT (inner, left, cross join; GROUP BY, HAVING, hàm
gộp; DISTINCT, ORDER BY, LIMIT), biểu thức, NOT NULL, UNIQUE, CHECK, transaction, pager, khung B-tree và một đoạn
VDBE. Chưa có: subquery, UNION, window function, view, trigger, khoá ngoại, WAL, VACUUM, ANALYZE, phần mở rộng.

## Kết luận

Phần **luật nghiệp vụ** dễ viết và dễ đọc: ràng buộc khi INSERT, 5 cách xử lý hàng trùng, các trạng thái của
pager, thứ tự ghi journal. Phần **thuật toán** (văn phạm, varint, chia trang B-tree, phát lại journal) gói thành
49 chỗ `ai`, mỗi chỗ một câu. Phần **bảo đảm đúng** thì S còn yếu: xem 5 điểm đầu dưới đây.

## Nên xem khi review

- Mục 2: Null trong so sánh, AND, OR, và phép tính.
- Mục 4 `prepare_row`, `place_row`, `update_row`: ràng buộc, OrReplace, UPDATE đổi rowid.
- Mục 6: các `invariant` của `Pager` và thứ tự journal, sync, ghi file.
- Mục 8 `end_dml`, `run_update`: OrFail, OrRollback, sửa hàng không gặp lại hàng vừa sửa.
- Mục 8: LEFT JOIN, câu gộp không có hàng nào, Null trong ORDER BY, thứ tự các bước của `select_rows`.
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

2. **`invariant` không nhắc được giá trị liệt kê.** `invariant state != WriterDbmod or ...` bị báo
   `unknown name WriterDbmod`, nên 4 trong 5 luật an toàn của `Pager` chưa kiểm được. Luật còn lại
   (`all p in dirty`) làm lệnh `holes` (lệnh đưa các chỗ `ai` cho AI viết) dừng với `too many holes`; bỏ luật đó ra
   thì liệt kê đủ 49 chỗ. Spec vẫn giữ cả 5.
3. **"Làm hết hoặc không làm gì" chỉ đúng với biến trong S.** `extern` đã ghi file thì không hoàn lại, nên
   rollback phải tự viết.
4. **Không nói được một số luật.** "Cell trong trang tăng dần theo rowid", "read_record(make_record(v)) == v"
   (function chưa có `ensure`), "mất phần journal chưa sync thì rollback vẫn đúng".
5. **Giữ một phần kết quả (OrFail) không tự nhiên.** Phải bắt lỗi, làm trên bản sao rồi gán lại.
6. **Giới hạn 64 function + action + extern một file** làm trình kiểm dừng. Đã nới lên 512 ở nhánh
   `claude/s-limits` (chưa merge). Vẫn chưa chia được spec ra nhiều file, và spec đã 62 KB trên giới hạn đọc
   65 KB, nên viết thêm nữa phải nới tiếp.
7. **Trình biên dịch chưa làm được kiểu đệ quy** (`Expr` chứa `Expr`): đọc và kiểm tên thì qua.
8. **Thư viện còn thiếu:** không có hàm sắp xếp, không chèn được vào giữa danh sách, không có `upper`, `max`;
   tràn số nguyên là dừng chương trình, nên luật "tràn thì tính bằng Real" phải để AI.
9. **Lặt vặt:** không có `set x = try ...`, không có số âm (phải viết `0 - 128`), không có `return` trống,
   không viết được văn phạm, `reject` phải đứng trước mọi lần ghi.

## Đã kiểm gì

- `python3 doc/s/parse.py`: đọc được cả file.
- Trình kiểm tên và `changes` ở `claude/s-limits`: qua, sau khi bỏ 4 `invariant` ở điểm 2.
- Chưa biên dịch được: trình biên dịch dừng ở `list of records is not supported yet`.
- Logic của spec chưa được chạy thử, nên hãy coi nó là bản nháp.
