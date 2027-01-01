# SQLite rút gọn, viết bằng S. Theo mã nguồn sqlite/sqlite 3.56.0 (thư mục src/).
# Phạm vi: CREATE/DROP TABLE, CREATE/DROP INDEX, INSERT, UPDATE, DELETE, SELECT (join, GROUP BY,
# HAVING, DISTINCT, ORDER BY, LIMIT),
# biểu thức, ràng buộc NOT NULL / UNIQUE / CHECK, BEGIN / COMMIT / ROLLBACK, rollback journal.
# Không có: subquery, UNION, window function, view, trigger, khoá ngoại, WAL, VACUUM.
# Đây là bản để review, chưa chạy được.
#
# Cách đọc:
#   câu lệnh S thường   luật đã chốt, AI phải giữ đúng
#   ai "..."            đoạn khó, nhờ AI viết từ mã C ghi ở chú thích ngay trên
#   extern              việc của hệ điều hành (đọc ghi file, khoá, số ngẫu nhiên)
#
# Các file:
#   types.sp        giá trị, kiểu cột, mã hoá bản ghi
#   expressions.sp  biểu thức, logic ba trị, so sánh
#   parsing.sp      tách từ, cây lệnh
#   schema.sp       bảng, index, ràng buộc
#   paging.sp       khoá, journal, commit, rollback
#   trees.sp        trang và cây
#   selects.sp      join, gộp nhóm, sắp xếp
#   statements.sp   chạy câu lệnh, transaction, INSERT, UPDATE, DELETE
#   bytecode.sp     bytecode (phần minh hoạ)
#
# Không có vòng lặp. Thay vào đó:
#   [e for x in xs where c]          danh sách mới
#   first x in xs where c            phần tử đầu tiên thoả c
#   a & b                            nối hai danh sách
#   lệnh for x in xs where c         làm lệnh cho từng phần tử, một dòng
#   đệ quy                           khi bước sau phụ thuộc bước trước


use io
use strings
use parsing from "parsing.sp"
use schema from "schema.sp"
use paging from "paging.sp"
use statements from "statements.sp"


main
    let db = Database(map of text to Table, 0)
    let pager = Pager(Open, NoLock, 1, 1, map of int to PageImage, list of int, list of int, false)
    let c = Connection(db, pager, true, db)
    try serve(c, strings.split(io.read_all(), "\n"))
    else
        io.print("error")

action serve(c: Connection, lines: list of text)
    changes c
    try handle(c, line) for line in lines

action handle(c: Connection, line: text) -> bool
    changes c
    let stmt = parse(tokenize(line)) else
        io.print("syntax error")
        return false
    let out = try run(c, stmt)
    else
        io.print("error")
        return false
    io.print(row) for row in out
    return true

limits
    default text max 10_000 bytes
    default list max 2_000
    default map max 1_000
