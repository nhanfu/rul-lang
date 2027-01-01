# Câu lệnh, autocommit và savepoint (main.c, vdbeaux.c)

use types from "types.sp"
use expressions from "expressions.sp"
use parsing from "parsing.sp"
use schema from "schema.sp"
use paging from "paging.sp"
use trees from "trees.sp"
use selects from "selects.sp"


type Connection = record
    db: Database
    pager: Pager
    autocommit: bool
    saved: Database          # ảnh chụp lúc BEGIN. SQLite thật không chép mà dựa vào journal.

# where.c rút gọn: chọn đường đi tới các hàng cần xét.
type Path = ByRowid(id: int) | ByIndex(index: Index, key: list of Value) | FullScan

function choose_path(table: Table, filter: Expr) -> Path
    tune "chọn index có nhiều cột đầu khớp nhất; có thống kê sqlite_stat1 thì chọn theo số hàng ước lượng"
    return ai "nếu filter (hoặc một vế AND) là rowid = hằng nguyên thì ByRowid; nếu là cột đầu của một index = hằng, cùng collation, thì ByIndex; còn lại FullScan" using table, filter

# S chưa có hàm sắp xếp.
function ascending(ids: list of int) -> list of int
    return ai "ids xếp tăng dần" using ids

# Đường nào cũng phải cho cùng kết quả với quét cả bảng rồi lọc.
function matching_rowids(table: Table, filter: Expr) -> list of int
    return [id for id in candidates(table, filter) where truth(eval(filter, table.columns, table.rows[id])) == Yes]

function candidates(table: Table, filter: Expr) -> list of int
    match choose_path(table, filter)
        case ByRowid(id)
            return [x for x in keys(table.rows) where x == id]
        case ByIndex(index, key)
            return lookup(index, key, table.columns)
        case FullScan
            return ascending(keys(table.rows))          # SQLite quét theo rowid tăng dần
    return list of int

action begin_txn(c: Connection, mode: LockMode)
    changes c.pager, c.autocommit, c.saved
    reject AlreadyInTxn if not c.autocommit
    if c.pager.state == Open
        try begin_read(c.pager)
    if mode != Deferred
        try begin_write(c.pager, mode)
    set c.saved = c.db
    set c.autocommit = false

action commit(c: Connection)
    changes c.pager, c.autocommit
    reject NoTxn if c.autocommit
    try commit_pages(c.pager)
    set c.autocommit = true

action rollback(c: Connection)
    changes c.db, c.pager, c.autocommit
    reject NoTxn if c.autocommit
    if c.pager.state != Open and c.pager.state != Reader and c.pager.state != Errored
        try rollback_write(c.pager)
    try end_read(c.pager)
    set c.db = c.saved
    set c.autocommit = true

# OP_Transaction: câu lệnh ghi tự mở transaction nếu chưa có.
action start_write(c: Connection)
    changes c.pager
    if c.pager.state == Open
        try begin_read(c.pager)
    if c.pager.state == Reader
        try begin_write(c.pager, Deferred)

# OP_Halt: ở chế độ autocommit thì commit luôn.
action finish_write(c: Connection)
    changes c.pager
    if c.autocommit
        try commit_pages(c.pager)

action run_create(c: Connection, name: text, columns: list of ColumnDef, checks: list of Expr)
    changes c.db.tables, c.db.schema_cookie, c.pager
    let root = c.pager.db_size + 1
    try create_table(c.db, name, columns, checks, root)
    try start_write(c)
    try write_page(c.pager, root, encode_page(Node(root, true, list of Cell, 0)))
    try write_page(c.pager, index.root_page, empty_index_page(index.root_page)) for index in c.db.tables[name].indexes
    try finish_write(c)

function empty_index_page(pgno: int) -> PageImage
    return ai "trang lá index rỗng (kiểu 10)" using pgno

action run_create_index(c: Connection, name: text, table: text, columns: list of text, unique: bool)
    changes c.db.tables, c.db.schema_cookie, c.pager
    let root = c.pager.db_size + 1
    try create_index(c.db, name, table, columns, unique, root)
    let entries = [entry for i in c.db.tables[table].indexes where i.name == name for entry in i.entries]
    try start_write(c)
    try write_page(c.pager, root, empty_index_page(root))
    try index_insert(c.pager, root, entry) for entry in entries
    try finish_write(c)

action run_drop_index(c: Connection, name: text)
    changes c.db.tables, c.db.schema_cookie, c.pager
    let doomed = [i for t in values(c.db.tables) for i in t.indexes where i.name == name]
    try drop_index(c.db, name)
    try start_write(c)
    try btree_drop(c.pager, i.root_page) for i in doomed
    try finish_write(c)

action run_drop_table(c: Connection, name: text)
    changes c.db.tables, c.db.schema_cookie, c.pager
    reject NoSuchTable if not (name in c.db.tables)
    let table = c.db.tables[name]
    try drop_table(c.db, name)
    try start_write(c)
    try btree_drop(c.pager, table.root_page)
    try btree_drop(c.pager, index.root_page) for index in table.indexes
    try finish_write(c)

# Phần chung của INSERT, UPDATE, DELETE: chỉ ghi xuống trang sau khi biết giữ thay đổi nào.
action save_rows(c: Connection, before: Table, table: Table, changed: list of int)
    changes c.db.tables, c.pager
    try start_write(c)
    try erase_row(c.pager, table, before.rows[id]) for id in changed where id in before.rows
    try write_row(c.pager, table, table.rows[id]) for id in changed where id in table.rows
    set c.db.tables[table.name] = table
    try finish_write(c)

action erase_row(pager: Pager, table: Table, row: Row)
    changes pager
    try btree_delete(pager, table.root_page, row.rowid)
    try index_delete(pager, index.root_page, entry_of(table, index, row)) for index in table.indexes

action write_row(pager: Pager, table: Table, row: Row)
    changes pager
    try btree_insert(pager, table.root_page, Cell(row.rowid, make_record(row.values), 0))
    try index_insert(pager, index.root_page, entry_of(table, index, row)) for index in table.indexes

# Một hàng vi phạm ràng buộc giữa câu lệnh (lỗi khác, như Mismatch, luôn bỏ cả câu):
#   OrFail       giữ các hàng trước đó
#   OrRollback   huỷ cả transaction
#   còn lại      bỏ cả câu
action end_dml(c: Connection, before: Table, table: Table, changed: list of int, failed: bool, how: OnConflict) -> text
    changes c.db, c.pager, c.autocommit
    if failed and how == OrRollback and not c.autocommit
        try rollback(c)
        return "constraint failed"
    if failed and how != OrFail
        return "constraint failed"
    try save_rows(c, before, table, changed)
    if failed
        return "constraint failed"
    return "ok"

function noted(changed: list of int, result: Stored) -> list of int
    if not result.stored
        return changed
    return dedup(changed & [result.rowid] & result.replaced)

# Kết quả của một câu ghi nhiều hàng.
type Batch = record
    changed: list of int
    failed: bool                        # dừng vì một hàng vi phạm ràng buộc

# Từng hàng một, hàng sau thấy hàng trước.
action insert_all(table: Table, rows: list of list of Value, how: OnConflict, changed: list of int) -> Batch
    changes table
    if count(rows) == 0
        return Batch(changed, false)
    let one = try insert_row(table, rows[0], how)
    else Unique
        return Batch(changed, true)
    else NotNull
        return Batch(changed, true)
    else Check
        return Batch(changed, true)
    let rest = try insert_all(table, rows.from(1), how, noted(changed, one))
    return rest

# ids đã gom trước khi sửa. written: rowid câu này vừa ghi, không sửa lại (bài toán Halloween).
action update_all(table: Table, ids: list of int, sets: list of Assign, how: OnConflict, changed: list of int, written: list of int) -> Batch
    changes table
    if count(ids) == 0
        return Batch(changed, false)
    let id = ids[0]
    if not (id in table.rows) or id in written       # OrReplace đã xoá, hoặc vừa ghi
        let later = try update_all(table, ids.from(1), sets, how, changed, written)
        return later
    let one = try update_row(table, id, sets, how)
    else Unique
        return Batch(changed, true)
    else NotNull
        return Batch(changed, true)
    else Check
        return Batch(changed, true)
    let rest = try update_all(table, ids.from(1), sets, how, noted(touched(changed, id, one), one), written_after(written, one))
    return rest

function touched(changed: list of int, id: int, one: Stored) -> list of int
    if one.stored
        return dedup(changed & [id])
    return changed

function written_after(written: list of int, one: Stored) -> list of int
    if one.stored
        return written & [one.rowid]
    return written

action run_insert(c: Connection, name: text, rows: list of list of Value, how: OnConflict) -> text
    changes c.db, c.pager, c.autocommit
    reject NoSuchTable if not (name in c.db.tables)
    let before = c.db.tables[name]
    let table = before                  # bản sao: sửa trên bản sao, xong mới gán lại
    let batch = try insert_all(table, rows, how, list of int)
    let status = try end_dml(c, before, table, batch.changed, batch.failed, how)
    return status

# update.c: gom rowid TRƯỚC rồi mới sửa.
action run_update(c: Connection, name: text, sets: list of Assign, filter: Expr, how: OnConflict) -> text
    changes c.db, c.pager, c.autocommit
    reject NoSuchTable if not (name in c.db.tables)
    let before = c.db.tables[name]
    reject NoSuchColumn if not resolve_names(filter, before.columns)
    reject NoSuchColumn if any a in sets: not resolve_names(a.value, before.columns)
    reject NoSuchColumn if any a in sets: column_index(before.columns, a.column) < 0 and not is_rowid_name(a.column)
    let table = before
    let targets = matching_rowids(before, filter)
    let batch = try update_all(table, targets, sets, how, list of int, list of int)
    let status = try end_dml(c, before, table, batch.changed, batch.failed, how)
    return status

# delete.c
action run_delete(c: Connection, name: text, filter: Expr) -> text
    tune "không có WHERE thì xoá cả cây một lần bằng btree_clear, khỏi xoá từng hàng (truncate optimization)"
    changes c.db, c.pager, c.autocommit
    reject NoSuchTable if not (name in c.db.tables)
    let before = c.db.tables[name]
    reject NoSuchColumn if not resolve_names(filter, before.columns)
    let table = before
    let targets = matching_rowids(before, filter)
    try remove_rows(table, targets)
    try save_rows(c, before, table, targets)
    return "ok"

action run(c: Connection, stmt: Stmt) -> list of text
    changes c
    let out = list of text
    let status = "ok"
    match stmt
        case CreateTable(name, columns, checks)
            try run_create(c, name, columns, checks)
        case CreateIndex(name, table, columns, unique)
            try run_create_index(c, name, table, columns, unique)
        case DropTable(name)
            try run_drop_table(c, name)
        case DropIndex(name)
            try run_drop_index(c, name)
        case Insert(table, rows, how)
            let inserted = try run_insert(c, table, rows, how)
            set status = inserted
        case Update(table, sets, filter, how)
            let updated = try run_update(c, table, sets, filter, how)
            set status = updated
        case Delete(table, filter)
            let deleted = try run_delete(c, table, filter)
            set status = deleted
        case Select(query)
            let found = try run_select(c, query)
            set out = found
        case Begin(mode)
            try begin_txn(c, mode)
        case Commit
            try commit(c)
        case Rollback
            try rollback(c)
    if status != "ok"
        add status to out
    return out
