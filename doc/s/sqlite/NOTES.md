# Viết thử SQLite bằng S: có dễ dùng không

Spec: [sqlite.sp](sqlite.sp), theo mã nguồn sqlite/sqlite 3.56.0. Không cần chạy được; để review.

## Kết luận

Phần **luật nghiệp vụ** dễ viết và dễ đọc: ràng buộc khi INSERT, 5 cách xử lý hàng trùng, các trạng thái của
pager, thứ tự ghi journal. Phần **thuật toán** (văn phạm, varint, chia trang B-tree, phát lại journal) gói thành
17 chỗ `ai`, mỗi chỗ một câu. Phần **bảo đảm đúng** thì S còn yếu: xem 5 điểm đầu dưới đây.

## Nên xem khi review

- Mục 3 `insert_row`: đúng ý SQLite chưa (chỉ "INTEGER PRIMARY KEY" là rowid, OrReplace với NOT NULL).
- Mục 5: các `invariant` của `Pager` và thứ tự journal, sync, ghi file.
- Mục 7 `run_insert`: OrFail, OrRollback, OrAbort.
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
   `unknown name WriterDbmod`, nên 4 trong 5 luật an toàn của `Pager` chưa kiểm được. Lệnh `holes` còn dừng với
   mã 63 mà không in gì. Spec vẫn giữ 4 luật này.
3. **"Làm hết hoặc không làm gì" chỉ đúng với biến trong S.** `extern` đã ghi file thì không hoàn lại, nên
   rollback phải tự viết.
4. **Không nói được một số luật.** "Cell trong trang tăng dần theo rowid", "read_record(make_record(v)) == v"
   (function chưa có `ensure`), "mất phần journal chưa sync thì rollback vẫn đúng".
5. **Giữ một phần kết quả (OrFail) không tự nhiên.** Phải bắt lỗi, làm trên bản sao rồi gán lại.
6. **Giới hạn 64 function + action + extern trong một file.** Spec có 66 nên trình kiểm dừng ở đó, và chưa chia
   được ra nhiều file.
7. **Lặt vặt:** không có `set x = try ...`, không có số âm (phải viết `0 - 128`), không có `return` trống,
   không có `upper` và `max`, không viết được văn phạm, `reject` phải đứng trước mọi lần ghi.

## Đã kiểm gì

- `python3 doc/s/parse.py`: đọc được cả file.
- Trình kiểm tên và `changes` (nhánh `claude/s-plan`, 8d484df4): qua, sau khi bỏ 4 `invariant` ở điểm 2 và kiểm
  mục 8 riêng vì điểm 6.
- Chưa biên dịch được: dừng ở `list of records is not supported yet`.
- Logic của spec chưa được chạy thử, nên hãy coi nó là bản nháp.
