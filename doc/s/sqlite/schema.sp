# Bảng, index và ràng buộc (build.c, insert.c, update.c, delete.c)

use types from "types.sp"
use expressions from "expressions.sp"
use parsing from "parsing.sp"


type Row = record
    rowid: int
    values: list of Value

type IndexEntry = record
    key: list of Value
    rowid: int

type Index = record
    name: text
    columns: list of text
    unique: bool
    root_page: int check value >= 2
    entries: list of IndexEntry         # mô hình: xếp theo key rồi rowid

type Table = record
    name: text
    root_page: int check value >= 2     # trang 1 là sqlite_schema
    columns: list of ColumnDef
    checks: list of Expr                # CHECK của cột và của bảng
    rows: map of int to Row             # mô hình: rowid -> hàng. Cách lưu trên trang ở mục 7.
    indexes: list of Index

type Database = record
    tables: map of text to Table
    schema_cookie: int check value >= 0

extern function os_random() -> int
    from c "libsqlite_os.so"
    ensure result >= 1

function has_duplicate_name(columns: list of ColumnDef) -> bool
    let names = [upper(c.name) for c in columns]
    return count(dedup(names)) < count(names)

function is_reserved(name: text) -> bool
    return strings.length(name) >= 7 and upper(strings.slice(name, 0, 7)) == "SQLITE_"

function index_exists(db: Database, name: text) -> bool
    return any table in values(db.tables): any index in table.indexes: index.name == name

# UNIQUE và PRIMARY KEY (trừ INTEGER PRIMARY KEY) được giữ bằng index tự tạo "sqlite_autoindex_*".
function auto_indexes(name: text, columns: list of ColumnDef, root: int) -> list of Index
    return ai "mỗi cột unique hoặc primary_key (trừ INTEGER PRIMARY KEY) một Index unique rỗng tên sqlite_autoindex_<bảng>_<số>, root_page liên tiếp từ root" using name, columns, root

# sqlite3EndTable (build.c)
action create_table(db: Database, name: text, columns: list of ColumnDef, checks: list of Expr, root: int)
    changes db.tables, db.schema_cookie
    reject TableExists     if name in db.tables or index_exists(db, name)
    reject NoColumns       if count(columns) == 0
    reject TooManyColumns  if count(columns) > 2_000
    reject DuplicateColumn if has_duplicate_name(columns)
    reject ReservedName    if is_reserved(name)
    reject NoSuchColumn    if any c in checks: not resolve_names(c, columns)
    add Table(name, root, columns, checks, map of int to Row, auto_indexes(name, columns, root + 1)) to db.tables at name
    increase db.schema_cookie by 1       # câu lệnh đã biên dịch trước đó phải biên dịch lại

function index_key(columns: list of ColumnDef, names: list of text, row: Row) -> list of Value
    return [column_value(columns, row, n) for n in names]

function has_null(key: list of Value) -> bool
    return any v in key: v == Null

# Tìm trong index (sqlite3BtreeIndexMoveto): mọi rowid có các cột đầu bằng key.
function lookup(index: Index, key: list of Value, columns: list of ColumnDef) -> list of int
    return ai "tìm nhị phân trong entries, trả rowid của mọi entry có các cột đầu bằng key theo compare và collation của cột" using index, key, columns

# Danh sách S chỉ thêm được vào cuối, nên chèn đúng chỗ phải nhờ AI.
function with_entry(entries: list of IndexEntry, entry: IndexEntry, columns: list of ColumnDef) -> list of IndexEntry
    return ai "entries sau khi chèn entry đúng thứ tự key rồi rowid" using entries, entry, columns

function ordered(entries: list of IndexEntry, columns: list of ColumnDef) -> list of IndexEntry
    return ai "entries xếp theo key (compare và collation của cột) rồi rowid" using entries, columns

# sqlite3CreateIndex: dựng index từ các hàng đang có; UNIQUE mà đã trùng thì không tạo.
action create_index(db: Database, name: text, table_name: text, columns: list of text, unique: bool, root: int)
    changes db.tables, db.schema_cookie
    reject NoSuchTable  if not (table_name in db.tables)
    reject IndexExists  if index_exists(db, name) or name in db.tables
    reject ReservedName if is_reserved(name) or is_reserved(table_name)
    let table = db.tables[table_name]
    reject NoSuchColumn if any c in columns: column_index(table.columns, c) < 0
    let entries = [IndexEntry(index_key(table.columns, columns, row), row.rowid) for row in values(table.rows)]
    let index = Index(name, columns, unique, root, ordered(entries, table.columns))
    reject Unique if unique and any e in index.entries: not has_null(e.key) and count(lookup(index, e.key, table.columns)) > 1
    add index to table.indexes
    set db.tables[table_name] = table
    increase db.schema_cookie by 1

action drop_index(db: Database, name: text)
    changes db.tables, db.schema_cookie
    let owner = first t in values(db.tables) where any i in t.indexes: i.name == name else reject NoSuchIndex
    reject AutoIndex if is_reserved(name)          # index của UNIQUE không xoá được
    set owner.indexes = [i for i in owner.indexes where i.name != name]
    set db.tables[owner.name] = owner
    increase db.schema_cookie by 1

action drop_table(db: Database, name: text)
    changes db.tables, db.schema_cookie
    reject NoSuchTable  if not (name in db.tables)
    reject ReservedName if is_reserved(name)
    remove name from db.tables
    increase db.schema_cookie by 1

# OP_NewRowid (vdbe.c): lớn nhất + 1; nếu đã chạm trần thì thử ngẫu nhiên 100 lần.
action new_rowid(table: Table) -> int
    if count(table.rows) == 0
        return 1
    let top = largest(keys(table.rows))
    if top < MAX_ROWID
        return top + 1
    let guess = try random_free(table, 100)
    return guess

function largest(ids: list of int) -> int
    let top = first a in ids where all b in ids: b <= a else return 0
    return top

action random_free(table: Table, tries: int) -> int
    require tries > 0 else Full
    let guess = os_random()
    if not (guess in table.rows)
        return guess
    let other = try random_free(table, tries - 1)
    return other

# sqlite3GenerateConstraintChecks (insert.c).


type Prepared = record
    skip: bool                          # true khi OrIgnore bỏ qua hàng
    row: Row

# Ép kiểu, NOT NULL, chọn rowid. keep là rowid cũ khi UPDATE, 0 khi INSERT.
action prepare_row(table: Table, input: list of Value, how: OnConflict, updating: bool, keep: int) -> Prepared
    reject WrongValueCount if count(input) != count(table.columns)
    let columns = table.columns
    let pk = rowid_column(columns)
    let typed = [apply_affinity(input[i], affinity_of(columns[i].declared)) for i in range(count(input))]
    # "INTEGER PRIMARY KEY" là rowid: chỉ nhận số nguyên; Null là để tự đánh số (UPDATE thì không được).
    reject Mismatch if pk >= 0 and not is_rowid_value(typed[pk], updating)
    # NOT NULL gặp Null: OrReplace có giá trị mặc định thì dùng, còn lại là lỗi.
    if any i in range(count(typed)): i != pk and columns[i].not_null and typed[i] == Null and not (how == OrReplace and columns[i].default_value != Null)
        reject NotNull if how != OrIgnore
        return Prepared(true, Row(0, list of Value))
    let cells = [with_default(columns[i], typed[i], i == pk) for i in range(count(typed))]
    let rowid = try rowid_for(table, typed, pk, updating, keep)
    if pk >= 0
        set cells[pk] = Int(rowid)
    return Prepared(false, Row(rowid, cells))

function is_rowid_value(v: Value, updating: bool) -> bool
    match v
        case Int(n)
            return true
        case Null
            return not updating
    return false

function with_default(column: ColumnDef, v: Value, is_rowid: bool) -> Value
    if v == Null and column.not_null and not is_rowid
        return column.default_value
    return v

function int_of(v: Value) -> int
    match v
        case Int(n)
            return n
    return 0

action rowid_for(table: Table, typed: list of Value, pk: int, updating: bool, keep: int) -> int
    if pk >= 0 and typed[pk] != Null
        return int_of(typed[pk])
    if updating
        return keep
    let fresh = try new_rowid(table)
    return fresh

# Các hàng đụng rowid hoặc đụng một index unique. Khoá có Null thì không đụng.
function conflicting_rows(table: Table, row: Row) -> list of int
    let same_rowid = [id for id in keys(table.rows) where id == row.rowid]
    let same_unique = [id for index in table.indexes where index.unique for id in clashes_in(table, index, row)]
    return dedup(same_rowid & same_unique)

function clashes_in(table: Table, index: Index, row: Row) -> list of int
    let key = index_key(table.columns, index.columns, row)
    if has_null(key)
        return list of int
    return lookup(index, key, table.columns)

action remove_rows(table: Table, ids: list of int)
    changes table.rows, table.indexes
    remove id from table.rows for id in ids
    set table.indexes = [without_rows(index, ids) for index in table.indexes]

function without_rows(index: Index, ids: list of int) -> Index
    let out = index
    set out.entries = [e for e in index.entries where not (e.rowid in ids)]
    return out

function entry_of(table: Table, index: Index, row: Row) -> IndexEntry
    return IndexEntry(index_key(table.columns, index.columns, row), row.rowid)

function with_row(table: Table, index: Index, row: Row) -> Index
    let out = index
    set out.entries = with_entry(index.entries, entry_of(table, index, row), table.columns)
    return out

type Stored = record
    stored: bool                        # false khi OrIgnore bỏ qua hàng
    rowid: int
    replaced: list of int               # các hàng OrReplace đã xoá

# Đặt một hàng vào bảng và mọi index, xử lý CHECK và trùng.
action place_row(table: Table, row: Row, how: OnConflict) -> Stored
    changes table.rows, table.indexes
    if any c in table.checks: truth(eval(c, table.columns, row)) == No
        if how == OrIgnore
            return Stored(false, 0, list of int)
        reject Check                    # CHECK với OrReplace cũng là lỗi; Null thì đạt
    let clashes = conflicting_rows(table, row)
    if count(clashes) > 0
        if how == OrIgnore
            return Stored(false, 0, list of int)
        reject Unique if how != OrReplace
        try remove_rows(table, clashes)
    add row to table.rows at row.rowid
    set table.indexes = [with_row(table, index, row) for index in table.indexes]
    ensure row.rowid in table.rows else Corrupt
    return Stored(true, row.rowid, clashes)

# Một hàng của INSERT (sqlite3Insert).
action insert_row(table: Table, input: list of Value, how: OnConflict) -> Stored
    changes table.rows, table.indexes
    let ready = try prepare_row(table, input, how, false, 0)
    if ready.skip
        return Stored(false, 0, list of int)
    let placed = try place_row(table, ready.row, how)
    return placed

# Giá trị mới của hàng: mọi biểu thức trong SET đọc giá trị CŨ.
function assigned(columns: list of ColumnDef, old_row: Row, sets: list of Assign) -> list of Value
    return [new_value(columns, old_row, sets, i) for i in range(count(columns))]

# Một cột được gán hai lần thì lần sau thắng.
function new_value(columns: list of ColumnDef, old_row: Row, sets: list of Assign, i: int) -> Value
    let hits = [a for a in sets where target_column(columns, a.column) == i]
    if count(hits) == 0
        return old_row.values[i]
    return eval(hits[count(hits) - 1].value, columns, old_row)

function target_column(columns: list of ColumnDef, name: text) -> int
    let i = column_index(columns, name)
    if i < 0 and is_rowid_name(name)
        return rowid_column(columns)
    return i

# UPDATE ... SET rowid = ... đổi khoá của hàng.
function assigned_rowid(columns: list of ColumnDef, old_row: Row, sets: list of Assign) -> int
    return ai "rowid mới nếu SET có rowid, oid hoặc _rowid_ (đổi sang số nguyên, không được thì giữ), không thì rowid cũ" using columns, old_row, sets

# Một hàng của UPDATE (sqlite3Update): gỡ hàng cũ rồi đặt hàng mới, nên luật trùng giống INSERT.
action update_row(table: Table, old_id: int, sets: list of Assign, how: OnConflict) -> Stored
    changes table
    let old_row = table.rows[old_id]
    let input = assigned(table.columns, old_row, sets)
    let keep = assigned_rowid(table.columns, old_row, sets)
    let ready = try prepare_row(table, input, how, true, keep)
    if ready.skip
        return Stored(false, 0, list of int)
    let before = table
    try remove_rows(table, [old_id])
    let placed = try place_row(table, ready.row, how)
    if not placed.stored
        set table = before              # OrIgnore: trả hàng cũ lại
    return placed
