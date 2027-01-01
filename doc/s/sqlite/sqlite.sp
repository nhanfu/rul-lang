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
# Mục lục: 1 giá trị, 2 biểu thức, 3 tách từ và phân tích, 4 bảng, index và ràng buộc,
#          5 mã hoá bản ghi, 6 pager và transaction, 7 B-tree, 8 SELECT, 9 câu lệnh, 10 VDBE, 11 main.

use io
use strings

const MAX_ROWID = 9223372036854775807


# ================= 1. Giá trị (vdbemem.c, build.c) =================

type Value = Null | Int(n: int) | Real(r: float) | Text(s: text) | Blob(bytes: list of int)

type Affinity = IntegerAff | TextAff | RealAff | NumericAff | BlobAff

# sqlite3AffinityType: kiểu cột suy ra từ tên kiểu người dùng viết.
function affinity_of(declared: text) -> Affinity
    let t = upper(declared)
    if "INT" in t
        return IntegerAff
    if "CHAR" in t or "CLOB" in t or "TEXT" in t
        return TextAff
    if t == "" or "BLOB" in t
        return BlobAff
    if "REAL" in t or "FLOA" in t or "DOUB" in t
        return RealAff
    return NumericAff

function upper(t: text) -> text
    return ai "chữ t viết hoa, chỉ đổi a-z" using t

# applyAffinity (vdbe.c): ép giá trị theo kiểu cột trước khi ghi.
function apply_affinity(v: Value, a: Affinity) -> Value
    return ai "như applyAffinity: IntegerAff, RealAff, NumericAff đổi Text thành số nếu đổi được mà không mất gì; TextAff đổi số thành chữ; BlobAff giữ nguyên; Null luôn giữ nguyên" using v, a


# ================= 2. Biểu thức (expr.c, vdbe.c, vdbeaux.c) =================

type Collation = Binary | NoCase | Rtrim

type BinOp = OpAdd | OpSub | OpMul | OpDiv | OpRem | OpConcat | OpEq | OpNe | OpLt | OpLe | OpGt | OpGe | OpAnd | OpOr | OpIs

type Expr = Literal(value: Value) | Column(name: text) | Not(inner: Expr) | IsNull(inner: Expr) | Binary2(op: BinOp, left: Expr, right: Expr) | Between(x: Expr, low: Expr, high: Expr) | InList(x: Expr, items: list of Expr) | Like(x: Expr, pattern: Expr) | Func(name: text, args: list of Expr)

# Logic ba trị: đúng, sai, không biết (Null).
type Truth = Yes | No | Unknown

# sqlite3VdbeBooleanValue
function truth(v: Value) -> Truth
    if v == Null
        return Unknown
    return ai "No khi v đổi ra số bằng 0, còn lại Yes" using v

function truth_value(t: Truth) -> Value
    match t
        case Yes
            return Int(1)
        case No
            return Int(0)
        case Unknown
            return Null

# OP_And, OP_Or, OP_Not: sai AND gì cũng sai; đúng OR gì cũng đúng.
function logic_and(a: Truth, b: Truth) -> Truth
    if a == No or b == No
        return No
    if a == Unknown or b == Unknown
        return Unknown
    return Yes

function logic_or(a: Truth, b: Truth) -> Truth
    if a == Yes or b == Yes
        return Yes
    if a == Unknown or b == Unknown
        return Unknown
    return No

function logic_not(a: Truth) -> Truth
    if a == Yes
        return No
    if a == No
        return Yes
    return Unknown

# Thứ tự lớp kiểu khi so sánh (sqlite3MemCompare): Null < số < chữ < blob.
function type_class(v: Value) -> int
    match v
        case Null
            return 0
        case Int(n)
            return 1
        case Real(r)
            return 1
        case Text(t)
            return 2
        case Blob(b)
            return 3

# Âm, 0 hoặc dương. Null bằng Null (dùng cho index và UNIQUE; WHERE xử lý Null riêng).
function compare(a: Value, b: Value, collation: Collation) -> int
    if type_class(a) != type_class(b)
        return type_class(a) - type_class(b)
    return ai "so hai giá trị cùng lớp (Null bằng Null): số theo giá trị (sqlite3IntFloatCompare cho int với real), chữ theo collation, blob theo byte" using a, b, collation

# OP_Add ... OP_Remainder: Null lan ra ngoài; chia cho 0 cho Null; tràn số nguyên thì tính bằng Real.
function arithmetic(op: BinOp, a: Value, b: Value) -> Value
    if a == Null or b == Null
        return Null
    return ai "đổi hai bên sang số như numericType; hai số nguyên thì tính nguyên, tràn i64 thì tính lại bằng float; chia hoặc lấy dư cho 0 thì Null" using op, a, b

function binary(op: BinOp, a: Value, b: Value, collation: Collation) -> Value
    if op == OpAnd
        return truth_value(logic_and(truth(a), truth(b)))
    if op == OpOr
        return truth_value(logic_or(truth(a), truth(b)))
    if op == OpIs
        if compare(a, b, collation) == 0
            return Int(1)
        return Int(0)
    if op == OpConcat
        if a == Null or b == Null
            return Null
        return ai "nối hai giá trị dưới dạng chữ" using a, b
    if op == OpAdd or op == OpSub or op == OpMul or op == OpDiv or op == OpRem
        return arithmetic(op, a, b)
    if a == Null or b == Null
        return Null                        # so sánh với Null thì không biết
    return compare_result(op, compare(a, b, collation))

function compare_result(op: BinOp, order: int) -> Value
    return ai "Int(1) hoặc Int(0) theo op (OpEq, OpNe, OpLt, OpLe, OpGt, OpGe) và dấu của order" using op, order

function column_index(columns: list of ColumnDef, name: text) -> int
    let i = 0
    while i < count(columns)
        if upper(columns[i].name) == upper(name)
            return i
        increase i by 1
    return 0 - 1

function is_rowid_name(name: text) -> bool
    let n = upper(name)
    return n == "ROWID" or n == "OID" or n == "_ROWID_"

# Vị trí cột INTEGER PRIMARY KEY, -1 nếu bảng không có. Chỉ đúng chữ "INTEGER" mới tính.
function rowid_column(columns: list of ColumnDef) -> int
    let i = 0
    while i < count(columns)
        if columns[i].primary_key and upper(columns[i].declared) == "INTEGER"
            return i
        increase i by 1
    return 0 - 1

# "rowid" và cột INTEGER PRIMARY KEY là cùng một thứ.
function column_value(columns: list of ColumnDef, row: Row, name: text) -> Value
    let i = column_index(columns, name)
    if i < 0
        return Int(row.rowid)              # resolve_names đã bảo đảm chỉ còn "rowid"
    return row.values[i]

# resolve.c: mọi tên cột phải có thật, kiểm một lần lúc biên dịch câu lệnh.
function resolve_names(e: Expr, columns: list of ColumnDef) -> bool
    return ai "true khi mọi Column trong e là tên cột trong columns hoặc rowid, oid, _rowid_" using e, columns

# Affinity và collation của một phép so sánh: sqlite3CompareAffinity, sqlite3BinaryCompareCollSeq.
function collation_of(columns: list of ColumnDef, left: Expr, right: Expr) -> Collation
    return ai "collation của cột bên trái nếu bên trái là cột, không thì của cột bên phải, không thì Binary" using columns, left, right

function eval(e: Expr, columns: list of ColumnDef, row: Row) -> Value
    match e
        case Literal(value)
            return value
        case Column(name)
            return column_value(columns, row, name)
        case Not(inner)
            return truth_value(logic_not(truth(eval(inner, columns, row))))
        case IsNull(inner)
            if eval(inner, columns, row) == Null
                return Int(1)
            return Int(0)
        case Binary2(op, left, right)
            let a = eval(left, columns, row)
            let b = eval(right, columns, row)
            return binary(op, a, b, collation_of(columns, left, right))
        case Between(x, low, high)
            let v = eval(x, columns, row)
            let above = binary(OpGe, v, eval(low, columns, row), collation_of(columns, x, low))
            let below = binary(OpLe, v, eval(high, columns, row), collation_of(columns, x, high))
            return truth_value(logic_and(truth(above), truth(below)))
        case InList(x, items)
            return ai "x IN (items): đúng khi bằng một phần tử; không bằng mà có Null thì Null; danh sách rỗng thì sai" using x, items, columns, row
        case Like(x, pattern)
            return ai "LIKE theo patternCompare trong func.c: % và _, ASCII không phân biệt hoa thường, Null thì Null" using x, pattern, columns, row
        case Func(name, args)
            return ai "hàm dựng sẵn trong func.c: abs, length, lower, upper, substr, coalesce, ifnull, typeof" using name, args, columns, row


# ================= 3. Tách từ và phân tích (tokenize.c, parse.y) =================

type TokenKind = Word | Number | Str | Punct | Done

type Token = record
    kind: TokenKind
    text: text
    next: int check value >= 0

# sqlite3GetToken: lấy một từ bắt đầu ở byte at.
function get_token(sql: text, at: int) -> Token
    return ai "từ bắt đầu ở vị trí at theo sqlite3GetToken: bỏ qua khoảng trắng, -- và /* */; trong chuỗi, hai dấu nháy là một; [x] `x` \"x\" là tên; hết chuỗi thì kind Done; next là vị trí ngay sau từ" using sql, at

function tokenize(sql: text) -> list of Token
    let tokens = list of Token
    let at = 0
    while at < strings.length(sql)
        let t = get_token(sql, at)
        if t.kind == Done
            stop
        add t to tokens
        set at = t.next
    return tokens

type LockMode = Deferred | Immediate | ExclusiveMode

# OE_* trong sqliteInt.h
type OnConflict = OrRollback | OrAbort | OrFail | OrIgnore | OrReplace

type ColumnDef = record
    name: text
    declared: text              # tên kiểu người dùng viết, ví dụ "INTEGER", "VARCHAR(10)"
    not_null: bool
    unique: bool
    primary_key: bool
    default_value: Value
    collation: Collation

# Một vế "cột = biểu thức" của UPDATE SET.
type Assign = record
    column: text
    value: Expr

type JoinKind = Inner | LeftOuter | CrossJoin

# Một bảng trong FROM. Bảng đầu tiên là Inner.
type Source = record
    table: text
    alias: text
    kind: JoinKind
    on: Expr                            # không viết ON thì Literal(Int(1))

type ResultColumn = record
    expr: Expr
    name: text

type OrderTerm = record
    expr: Expr
    descending: bool
    nulls_last: bool                    # mặc định: ASC thì Null đứng đầu, DESC thì đứng cuối

type Query = record
    distinct: bool
    columns: list of ResultColumn
    sources: list of Source
    filter: Expr
    group_by: list of Expr
    having: Expr
    order_by: list of OrderTerm
    limit: int                          # số âm là không giới hạn
    offset: int

type Stmt = CreateTable(name: text, columns: list of ColumnDef, checks: list of Expr) | CreateIndex(name: text, table: text, columns: list of text, unique: bool) | DropTable(name: text) | DropIndex(name: text) | Insert(table: text, rows: list of list of Value, how: OnConflict) | Update(table: text, sets: list of Assign, filter: Expr, how: OnConflict) | Delete(table: text, filter: Expr) | Select(query: Query) | Begin(mode: LockMode) | Commit | Rollback

# parse.y là văn phạm LALR hơn 2.000 dòng. S không viết được văn phạm nên để AI.
function parse(tokens: list of Token) -> Stmt?
    return ai "cây lệnh của tập con CREATE/DROP TABLE, CREATE [UNIQUE] INDEX, DROP INDEX, INSERT [OR ...] VALUES, UPDATE [OR ...] SET [WHERE], DELETE FROM [WHERE], SELECT [DISTINCT] ... FROM ... [INNER|LEFT|CROSS] JOIN ... ON, WHERE, GROUP BY, HAVING, ORDER BY [ASC|DESC] [NULLS FIRST|LAST], LIMIT [OFFSET] (USING và NATURAL đổi thành ON; không có thì filter, on, having là Literal(Int(1)), limit là -1, offset là 0), BEGIN, COMMIT, ROLLBACK; độ ưu tiên toán tử theo parse.y; CHECK của cột và bảng vào checks; không có WHERE thì filter là Literal(Int(1)); sai cú pháp thì none" using tokens


# ================= 4. Bảng, index và ràng buộc (build.c, insert.c, update.c, delete.c) =================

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
    let seen = list of text
    for each c in columns
        let n = upper(c.name)
        if n in seen
            return true
        add n to seen
    return false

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
    let key = list of Value
    for each n in names
        add column_value(columns, row, n) to key
    return key

function has_null(key: list of Value) -> bool
    return any v in key: v == Null

# Tìm trong index (sqlite3BtreeIndexMoveto): mọi rowid có các cột đầu bằng key.
function lookup(index: Index, key: list of Value, columns: list of ColumnDef) -> list of int
    return ai "tìm nhị phân trong entries, trả rowid của mọi entry có các cột đầu bằng key theo compare và collation của cột" using index, key, columns

# Danh sách S chỉ thêm được vào cuối, nên chèn đúng chỗ phải nhờ AI.
function with_entry(entries: list of IndexEntry, entry: IndexEntry, columns: list of ColumnDef) -> list of IndexEntry
    return ai "entries sau khi chèn entry đúng thứ tự key rồi rowid" using entries, entry, columns

function without_entry(entries: list of IndexEntry, rowid: int) -> list of IndexEntry
    let kept = list of IndexEntry
    for each e in entries
        if e.rowid != rowid
            add e to kept
    return kept

# sqlite3CreateIndex: dựng index từ các hàng đang có; UNIQUE mà đã trùng thì không tạo.
action create_index(db: Database, name: text, table_name: text, columns: list of text, unique: bool, root: int)
    changes db.tables, db.schema_cookie
    reject NoSuchTable  if not (table_name in db.tables)
    reject IndexExists  if index_exists(db, name) or name in db.tables
    reject ReservedName if is_reserved(name) or is_reserved(table_name)
    let table = db.tables[table_name]
    reject NoSuchColumn if any c in columns: column_index(table.columns, c) < 0
    let index = Index(name, columns, unique, root, list of IndexEntry)
    for each row in values(table.rows)
        let key = index_key(table.columns, columns, row)
        if unique and not has_null(key) and count(lookup(index, key, table.columns)) > 0
            reject Unique
        set index.entries = with_entry(index.entries, IndexEntry(key, row.rowid), table.columns)
    add index to table.indexes
    set db.tables[table_name] = table
    increase db.schema_cookie by 1

action drop_index(db: Database, name: text)
    changes db.tables, db.schema_cookie
    reject NoSuchIndex if not index_exists(db, name)
    reject AutoIndex   if is_reserved(name)       # index của UNIQUE không xoá được
    for each table in values(db.tables) where any index in table.indexes: index.name == name
        let changed = table
        let kept = list of Index
        for each index in table.indexes
            if index.name != name
                add index to kept
        set changed.indexes = kept
        set db.tables[changed.name] = changed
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
    let top = 0
    for each k in keys(table.rows)
        if k > top
            set top = k
    if top < MAX_ROWID
        return top + 1
    let tries = 0
    while tries < 100
        let guess = os_random()
        if not (guess in table.rows)
            return guess
        increase tries by 1
    require false else Full

# sqlite3GenerateConstraintChecks (insert.c): giá trị cột sau khi xét NOT NULL.
# NOT NULL gặp Null: OrReplace lấy giá trị mặc định, còn lại là lỗi.
function fill_not_null(column: ColumnDef, v: Value, how: OnConflict) -> Value?
    if not column.not_null or v != Null
        return v
    if how == OrReplace and column.default_value != Null
        return column.default_value
    return none

type Prepared = record
    skip: bool                          # true khi OrIgnore bỏ qua hàng
    row: Row

# Ép kiểu, NOT NULL, chọn rowid. keep là rowid cũ khi UPDATE, 0 khi INSERT.
action prepare_row(table: Table, input: list of Value, how: OnConflict, updating: bool, keep: int) -> Prepared
    reject WrongValueCount if count(input) != count(table.columns)
    let row_values = list of Value
    let rowid = keep
    let given = updating
    let pk_at = 0 - 1
    let i = 0
    while i < count(input)
        let column = table.columns[i]
        let v = apply_affinity(input[i], affinity_of(column.declared))
        # "INTEGER PRIMARY KEY" là rowid; "INT PRIMARY KEY" thì không.
        if i == rowid_column(table.columns)
            set pk_at = i
            match v
                case Int(n)
                    set rowid = n
                    set given = true
                case Null
                    reject Mismatch if updating
                case Real(r)
                    reject Mismatch
                case Text(s)
                    reject Mismatch
                case Blob(b)
                    reject Mismatch
        else
            let filled = fill_not_null(column, v, how) else
                if how == OrIgnore
                    return Prepared(true, Row(0, list of Value))
                reject NotNull
            set v = filled
        add v to row_values
        increase i by 1
    if not given
        let fresh = try new_rowid(table)
        set rowid = fresh
    if pk_at >= 0
        set row_values[pk_at] = Int(rowid)
    return Prepared(false, Row(rowid, row_values))

# Các hàng đụng rowid hoặc đụng một index unique. Khoá có Null thì không đụng.
function conflicting_rows(table: Table, row: Row) -> list of int
    let found = list of int
    if row.rowid in table.rows
        add row.rowid to found
    for each index in table.indexes where index.unique
        let key = index_key(table.columns, index.columns, row)
        if not has_null(key)
            for each id in lookup(index, key, table.columns)
                if not (id in found)
                    add id to found
    return found

action remove_row(table: Table, rowid: int)
    changes table.rows, table.indexes
    remove rowid from table.rows
    for each index in table.indexes
        set index.entries = without_entry(index.entries, rowid)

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
        for each old_id in clashes
            try remove_row(table, old_id)
    add row to table.rows at row.rowid
    for each index in table.indexes
        let key = index_key(table.columns, index.columns, row)
        set index.entries = with_entry(index.entries, IndexEntry(key, row.rowid), table.columns)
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
    let out = old_row.values
    for each a in sets
        let i = column_index(columns, a.column)
        if i < 0 and is_rowid_name(a.column)
            set i = rowid_column(columns)
        if i >= 0
            set out[i] = eval(a.value, columns, old_row)
    return out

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
    try remove_row(table, old_id)
    let placed = try place_row(table, ready.row, how)
    if not placed.stored
        set table = before              # OrIgnore: trả hàng cũ lại
    return placed


# ================= 5. Mã hoá bản ghi (vdbeaux.c, util.c) =================

# sqlite3VdbeSerialType: bảng 0..13+ trong file format.
function serial_type(v: Value) -> int
    match v
        case Null
            return 0
        case Int(n)
            if n == 0
                return 8
            if n == 1
                return 9
            if n >= 0 - 128 and n <= 127
                return 1
            if n >= 0 - 32_768 and n <= 32_767
                return 2
            if n >= 0 - 8_388_608 and n <= 8_388_607
                return 3
            if n >= 0 - 2_147_483_648 and n <= 2_147_483_647
                return 4
            if n >= 0 - 140_737_488_355_328 and n <= 140_737_488_355_327
                return 5
            return 6
        case Real(r)
            return 7
        case Text(s)
            return 13 + 2 * strings.length(s)
        case Blob(b)
            return 12 + 2 * count(b)

# sqlite3VdbeSerialTypeLen
function payload_size(kind: int) -> int
    if kind >= 12
        return (kind - 12) / 2
    let sizes = [0, 1, 2, 3, 4, 6, 8, 8, 0, 0, 0, 0]
    return sizes[kind]

# sqlite3PutVarint (util.c): 1..9 byte, 7 bit mỗi byte, byte thứ 9 đủ 8 bit.
function put_varint(n: int) -> list of int
    return ai "các byte varint của n như sqlite3PutVarint" using n

function get_varint(bytes: list of int, at: int) -> int
    return ai "số đọc từ varint bắt đầu ở at như sqlite3GetVarint" using bytes, at

# OP_MakeRecord: [độ dài header][serial type từng cột][dữ liệu từng cột]
function make_record(values: list of Value) -> list of int
    return ai "bản ghi theo file format: header gồm độ dài header và serial_type của từng giá trị, sau đó là dữ liệu big-endian" using values

function read_record(bytes: list of int) -> list of Value
    return ai "ngược của make_record; read_record(make_record(v)) phải bằng v" using bytes


# ================= 6. Pager và transaction (pager.c, os.h) =================

type LockLevel = NoLock | SharedLock | ReservedLock | PendingLock | ExclusiveLock

type PagerState = Open | Reader | WriterLocked | WriterCachemod | WriterDbmod | WriterFinished | Errored

type PageImage = record
    bytes: list of int

type Pager = record
    state: PagerState
    lock: LockLevel
    db_size: int check value >= 0         # số trang hiện tại
    orig_size: int check value >= 0       # số trang lúc bắt đầu transaction
    cache: map of int to PageImage
    dirty: list of int                    # trang đã sửa trong cache
    journaled: list of int                # trang đã chép bản gốc vào journal
    synced: bool                          # journal đã xuống đĩa
    # Các luật an toàn (đầu file pager.c, mục "invariants")
    invariant state != WriterFinished or synced                   # (1) journal xuống đĩa trước
    invariant state != WriterDbmod or lock == ExclusiveLock       # (12)
    invariant state != WriterFinished or lock == ExclusiveLock
    invariant state == Open or state == Errored or lock != NoLock  # (13)
    invariant all p in dirty: p > orig_size or p in journaled     # (1a)(1c)

extern function os_lock(level: LockLevel) -> bool
    from c "libsqlite_os.so"

extern function os_unlock(level: LockLevel) -> bool
    from c "libsqlite_os.so"

extern function os_read_page(pgno: int) -> PageImage
    from c "libsqlite_os.so"
    reject IoError

extern function os_write_page(pgno: int, page: PageImage) -> bool
    from c "libsqlite_os.so"
    reject IoError

extern function os_truncate(pages: int) -> bool
    from c "libsqlite_os.so"
    reject IoError

extern function journal_append(pgno: int, page: PageImage) -> bool
    from c "libsqlite_os.so"
    reject IoError

extern function journal_sync() -> bool
    from c "libsqlite_os.so"
    reject IoError

extern function db_sync() -> bool
    from c "libsqlite_os.so"
    reject IoError

extern function journal_delete() -> bool
    from c "libsqlite_os.so"
    reject IoError

# Có journal "nóng" (lần trước chết giữa chừng) thì phải phát lại trước khi đọc.
extern function journal_is_hot() -> bool
    from c "libsqlite_os.so"

action lock_to(pager: Pager, level: LockLevel)
    changes pager.lock
    reject Busy if not os_lock(level)
    set pager.lock = level

action unlock_to(pager: Pager, level: LockLevel)
    changes pager.lock
    try os_unlock(level)
    set pager.lock = level

# sqlite3PagerSharedLock: OPEN -> READER
action begin_read(pager: Pager)
    changes pager.state, pager.lock, pager.cache
    reject Misuse if pager.state != Open
    try lock_to(pager, SharedLock)
    if journal_is_hot()
        try lock_to(pager, ExclusiveLock)
        try playback(pager)
        try unlock_to(pager, SharedLock)
    set pager.state = Reader

# pager_unlock: READER hoặc ERROR -> OPEN
action end_read(pager: Pager)
    changes pager.state, pager.lock, pager.cache
    if pager.state == Reader or pager.state == Errored
        try unlock_to(pager, NoLock)
        set pager.cache = map of int to PageImage
        set pager.state = Open

# sqlite3PagerBegin: READER -> WRITER_LOCKED
action begin_write(pager: Pager, mode: LockMode)
    changes pager.state, pager.lock, pager.orig_size, pager.dirty, pager.journaled, pager.synced
    reject Misuse if pager.state != Reader
    if mode == ExclusiveMode
        try lock_to(pager, ExclusiveLock)
    else
        try lock_to(pager, ReservedLock)
    set pager.orig_size = pager.db_size
    set pager.dirty = list of int
    set pager.journaled = list of int
    set pager.synced = false
    set pager.state = WriterLocked

# sqlite3PagerWrite: chép bản gốc vào journal RỒI MỚI được sửa.
action write_page(pager: Pager, pgno: int, page: PageImage)
    changes pager.state, pager.cache, pager.dirty, pager.journaled, pager.synced, pager.db_size
    reject Misuse if pager.state != WriterLocked and pager.state != WriterCachemod and pager.state != WriterDbmod
    if pgno <= pager.orig_size and not (pgno in pager.journaled)
        let original = try os_read_page(pgno)
        try journal_append(pgno, original)
        add pgno to pager.journaled
        set pager.synced = false
    add page to pager.cache at pgno
    if not (pgno in pager.dirty)
        add pgno to pager.dirty
    if pgno > pager.db_size
        set pager.db_size = pgno
    if pager.state == WriterLocked
        set pager.state = WriterCachemod

# syncJournal: CACHEMOD -> DBMOD. Khoá PENDING do hệ điều hành tự lấy trên đường lên EXCLUSIVE.
action sync_journal(pager: Pager)
    changes pager.state, pager.lock, pager.synced
    reject Misuse if pager.state != WriterCachemod
    try lock_to(pager, ExclusiveLock)
    try journal_sync()
    set pager.synced = true
    set pager.state = WriterDbmod

# sqlite3PagerCommitPhaseOne: ghi trang bẩn xuống file rồi sync.
action commit_one(pager: Pager)
    changes pager.state, pager.lock, pager.synced
    reject Misuse if pager.state != WriterCachemod and pager.state != WriterDbmod
    if pager.state == WriterCachemod
        try sync_journal(pager)
    else if not pager.synced
        try journal_sync()
        set pager.synced = true
    for each p in pager.dirty
        try os_write_page(p, pager.cache[p])
    try db_sync()                          # (5) xong hết rồi mới được xoá journal
    set pager.state = WriterFinished
    ensure pager.synced else JournalNotSynced

# sqlite3PagerCommitPhaseTwo: xoá journal. Đây là điểm commit.
action commit_two(pager: Pager)
    changes pager.state, pager.lock, pager.dirty, pager.journaled
    reject Misuse if pager.state != WriterFinished and pager.state != WriterLocked
    if pager.state == WriterFinished
        try journal_delete()
    try end_write(pager)

action end_write(pager: Pager)
    changes pager.state, pager.lock, pager.dirty, pager.journaled
    set pager.dirty = list of int
    set pager.journaled = list of int
    try unlock_to(pager, SharedLock)
    set pager.state = Reader

action commit_pages(pager: Pager)
    changes pager
    if pager.state == WriterCachemod or pager.state == WriterDbmod
        try commit_one(pager)
    if pager.state == WriterFinished or pager.state == WriterLocked
        try commit_two(pager)
    try end_read(pager)

# pager_playback: chép bản gốc từ journal về file, cắt file về cỡ cũ (8).
action playback(pager: Pager)
    changes pager.cache
    ai do "đọc lần lượt các bản ghi journal, kiểm checksum, ghi bản gốc về đúng trang, cắt file về cỡ lúc bắt đầu, sync, xoá cache, xong hết mới xoá journal; như pager_playback" using pager changes pager.cache

action rollback_write(pager: Pager)
    changes pager.state, pager.lock, pager.dirty, pager.journaled, pager.cache, pager.db_size
    reject Misuse if pager.state == Open or pager.state == Reader or pager.state == Errored
    let broken = false
    if pager.state == WriterDbmod or pager.state == WriterFinished
        try playback(pager)                # file đã bị sửa, phải chép lại
        else
            set broken = true
    else if pager.state == WriterCachemod
        try journal_delete()               # file chưa bị sửa, chỉ bỏ journal
    if broken
        set pager.state = Errored          # không hoàn tác được: khoá pager lại
    else
        set pager.cache = map of int to PageImage
        set pager.db_size = pager.orig_size
        try end_write(pager)


# ================= 7. B-tree (btree.c, btreeInt.h) =================

# Một trang bảng: lá chứa (rowid, bản ghi); nút trong chứa (rowid, trang con).
type Cell = record
    rowid: int
    payload: list of int
    child: int

type Node = record
    pgno: int check value >= 1
    leaf: bool
    cells: list of Cell              # phải tăng dần theo rowid (S chưa viết được luật này)
    right_child: int

function decode_page(page: PageImage, pgno: int) -> Node
    return ai "giải mã trang b-tree bảng theo btreeInitPage: header 8 hoặc 12 byte, mảng con trỏ cell, cell; trang 1 có thêm 100 byte header file" using page, pgno

function encode_page(node: Node) -> PageImage
    return ai "ngược của decode_page; cell lớn hơn ngưỡng thì phần dư sang trang overflow" using node

action read_node(pager: Pager, pgno: int) -> Node
    reject Misuse if pager.state == Open or pager.state == Errored
    if pgno in pager.cache
        return decode_page(pager.cache[pgno], pgno)
    let page = try os_read_page(pgno)
    return decode_page(page, pgno)

# sqlite3BtreeTableMoveto: đi từ gốc xuống lá chứa rowid.
action seek(pager: Pager, root: int, rowid: int) -> Node
    let node = try read_node(pager, root)
    while not node.leaf
        let next_page = node.right_child
        for each c in node.cells
            if rowid <= c.rowid
                set next_page = c.child
                stop
        let below = try read_node(pager, next_page)
        set node = below
    return node

# sqlite3BtreeInsert + balance(): phần khó nhất của btree.c (hơn 1.000 dòng).
action btree_insert(pager: Pager, root: int, cell: Cell)
    tune "khi rowid tăng dần thì thêm trang mới bên phải, khỏi chia lại các trang cũ"
    changes pager
    ai do "chèn cell vào cây có gốc root, thay cell cũ nếu trùng rowid; trang đầy thì chia như balance(); gốc giữ nguyên số trang; mọi trang sửa phải đi qua write_page" using pager, root, cell changes pager

action btree_delete(pager: Pager, root: int, rowid: int)
    changes pager
    ai do "xoá cell rowid khỏi cây gốc root, gộp trang vơi như balance(), trả trang trống về freelist; mọi trang sửa qua write_page" using pager, root, rowid changes pager

# Cây của index: khoá là cả bản ghi (các cột rồi rowid), trang loại 2 và 10.
action index_insert(pager: Pager, root: int, entry: IndexEntry)
    changes pager
    ai do "chèn bản ghi make_record(key, rowid) vào b-tree index gốc root, đúng thứ tự so sánh của index, chia trang như balance()" using pager, root, entry changes pager

action index_delete(pager: Pager, root: int, entry: IndexEntry)
    changes pager
    ai do "xoá entry khỏi b-tree index gốc root, gộp trang vơi, trả trang trống về freelist" using pager, root, entry changes pager

# OP_Clear: trả mọi trang của cây về freelist, giữ trang gốc.
action btree_clear(pager: Pager, root: int)
    changes pager
    ai do "xoá hết nội dung cây gốc root như sqlite3BtreeClearTable" using pager, root changes pager

# OP_Destroy: bỏ cả trang gốc.
action btree_drop(pager: Pager, root: int)
    changes pager
    ai do "như sqlite3BtreeDropTable: xoá cây rồi trả trang gốc về freelist" using pager, root changes pager


# ================= 8. SELECT (select.c, resolve.c, func.c) =================

# Kết quả trung gian: tên cột đầy đủ "bí_danh.cột" và các hàng.
type Relation = record
    columns: list of ColumnDef
    rows: list of Row

# Thêm bí danh vào tên cột, và một cột rowid ẩn cho mỗi bảng.
function qualified(columns: list of ColumnDef, alias: text) -> list of ColumnDef
    let out = list of ColumnDef
    for each c in columns
        let renamed = c
        set renamed.name = "{alias}.{c.name}"
        add renamed to out
    add ColumnDef("{alias}.rowid", "INTEGER", false, false, false, Null, Binary) to out
    return out

function scan(db: Database, source: Source) -> Relation
    let table = db.tables[source.table]
    let out = Relation(qualified(table.columns, source.alias), list of Row)
    for each id in ascending(keys(table.rows))
        let row = table.rows[id]
        let cells = row.values
        add Int(id) to cells
        add Row(id, cells) to out.rows
    return out

function glue(a: Row, b: Row) -> Row
    let cells = a.values
    for each v in b.values
        add v to cells
    return Row(0, cells)

function null_row(width: int) -> Row
    let cells = list of Value
    while count(cells) < width
        add Null to cells
    return Row(0, cells)

# Vòng lặp lồng. ON quyết định hàng nào khớp; LEFT JOIN giữ hàng trái không khớp, bên phải toàn Null.
function join(left: Relation, right: Relation, kind: JoinKind, on: Expr) -> Relation
    tune "bảng trong có index khớp điều kiện ON thì tra index thay vì quét; chọn thứ tự bảng như where.c (chỉ inner join được đổi thứ tự)"
    let columns = left.columns
    for each c in right.columns
        add c to columns
    let out = Relation(columns, list of Row)
    for each a in left.rows
        let matched = false
        for each b in right.rows
            let joined = glue(a, b)
            if truth(eval(on, columns, joined)) == Yes
                add joined to out.rows
                set matched = true
        if kind == LeftOuter and not matched
            add glue(a, null_row(count(right.columns))) to out.rows
    return out

# Bắt đầu từ một hàng rỗng, nên SELECT không có FROM cũng ra một hàng.
function from_clause(db: Database, sources: list of Source) -> Relation
    let out = Relation(list of ColumnDef, [Row(0, list of Value)])
    for each source in sources
        set out = join(out, scan(db, source), source.kind, source.on)
    return out

# min và max hai đối số trở lên là hàm thường, không phải hàm gộp.
function is_aggregate(e: Expr) -> bool
    return ai "true khi e có lời gọi count, sum, total, avg, group_concat, hoặc min, max với đúng một đối số" using e

function extreme(name: text, present: list of Value, collation: Collation) -> Value
    let best = present[0]
    for each v in present
        let order = compare(v, best, collation)
        if (name == "min" and order < 0) or (name == "max" and order > 0)
            set best = v
    return best

# func.c. Null bị bỏ qua. sum của rỗng là Null, total của rỗng là 0.0.
# count(*) đếm mọi hàng: đầu vào là Int(1) cho mỗi hàng. Chưa có count(DISTINCT x).
function aggregate(name: text, inputs: list of Value, collation: Collation) -> Value
    let present = list of Value
    for each v in inputs
        if v != Null
            add v to present
    if name == "count"
        return Int(count(present))
    if name == "total"
        return ai "tổng kiểu float, rỗng thì 0.0" using present
    if count(present) == 0
        return Null
    if name == "min" or name == "max"
        return extreme(name, present, collation)
    return ai "sum: toàn số nguyên thì cộng chính xác, vừa i64 thì Int, vượt thì Real; có số thực thì Real (sumStep, sumFinalize). avg: Real. group_concat: nối bằng dấu phẩy" using name, present

function with_aggregates(e: Expr, columns: list of ColumnDef, rows: list of Row) -> Expr
    return ai "e sau khi thay mỗi lời gọi hàm gộp bằng Literal(aggregate(...)), đối số tính bằng eval trên từng hàng của rows" using e, columns, rows

type Group = record
    key: list of Value
    rows: list of Row

function find_group(groups: list of Group, key: list of Value) -> int
    return ai "vị trí nhóm có key bằng key (theo compare với collation của biểu thức, Null bằng Null), không có thì -1" using groups, key

function make_groups(input: Relation, group_by: list of Expr) -> list of Group
    let groups = list of Group
    if count(group_by) == 0
        add Group(list of Value, input.rows) to groups     # đúng một nhóm, kể cả khi không có hàng: count(*) = 0
        return groups
    for each row in input.rows
        let key = list of Value
        for each e in group_by
            add eval(e, input.columns, row) to key
        let at = find_group(groups, key)
        if at < 0
            add Group(key, [row]) to groups
        else
            add row to groups[at].rows
    return groups

# Cột không nằm trong hàm gộp lấy từ một hàng của nhóm.
function representative(query: Query, columns: list of ColumnDef, rows: list of Row) -> Row
    if count(rows) == 0
        return null_row(count(columns))
    return ai "nếu câu lệnh có đúng một min() hoặc max() thì hàng đạt giá trị đó, không thì một hàng bất kỳ của nhóm" using query, columns, rows

type OutputRow = record
    cells: list of Value
    sort_key: list of Value

function project(query: Query, columns: list of ColumnDef, row: Row) -> OutputRow
    let cells = list of Value
    for each r in query.columns
        add eval(r.expr, columns, row) to cells
    let sort_key = list of Value
    for each t in query.order_by
        add eval(t.expr, columns, row) to sort_key
    return OutputRow(cells, sort_key)

# Câu lệnh của một nhóm: mọi hàm gộp đã thành giá trị.
function for_group(query: Query, columns: list of ColumnDef, rows: list of Row) -> Query
    let out = query
    for each r in out.columns
        set r.expr = with_aggregates(r.expr, columns, rows)
    for each t in out.order_by
        set t.expr = with_aggregates(t.expr, columns, rows)
    set out.having = with_aggregates(out.having, columns, rows)
    return out

function grouped(query: Query, input: Relation) -> list of OutputRow
    let out = list of OutputRow
    for each g in make_groups(input, query.group_by)
        let row = representative(query, input.columns, g.rows)
        let ready = for_group(query, input.columns, g.rows)
        if truth(eval(ready.having, input.columns, row)) == Yes
            add project(ready, input.columns, row) to out
    return out

# Âm nghĩa là a đứng trước b. NULLS FIRST/LAST không bị DESC đảo lại.
function order_of(a: OutputRow, b: OutputRow, terms: list of OrderTerm) -> int
    let i = 0
    while i < count(terms)
        let t = terms[i]
        let x = a.sort_key[i]
        let y = b.sort_key[i]
        if x == Null and y != Null
            if t.nulls_last
                return 1
            return 0 - 1
        if y == Null and x != Null
            if t.nulls_last
                return 0 - 1
            return 1
        let order = compare(x, y, term_collation(t.expr))
        if order != 0
            if t.descending
                return 0 - order
            return order
        increase i by 1
    return 0

function term_collation(e: Expr) -> Collation
    return ai "collation của cột nếu e là cột, không thì Binary" using e

function sorted_rows(rows: list of OutputRow, terms: list of OrderTerm) -> list of OutputRow
    tune "thứ tự index đã đúng ORDER BY thì khỏi sắp; có LIMIT thì chỉ giữ số hàng cần (sorter của select.c)"
    return ai "sắp rows ổn định theo order_of" using rows, terms

function distinct_rows(rows: list of OutputRow) -> list of OutputRow
    return ai "bỏ hàng có cells bằng một hàng đứng trước (theo collation của cột, Null bằng Null)" using rows

# offset âm coi như 0, limit âm là lấy hết.
function window(rows: list of OutputRow, limit: int, offset: int) -> list of OutputRow
    let out = list of OutputRow
    let i = 0
    for each r in rows
        if i >= offset and (limit < 0 or count(out) < limit)
            add r to out
        increase i by 1
    return out

function render(cells: list of Value) -> text
    return ai "các giá trị nối bằng |, Null in ra rỗng, như shell sqlite3" using cells

# sqlite3Select: FROM, WHERE, GROUP BY và hàm gộp, HAVING, cột kết quả, DISTINCT, ORDER BY, LIMIT.
function select_rows(db: Database, query: Query) -> list of text
    let joined = from_clause(db, query.sources)
    let kept = Relation(joined.columns, list of Row)
    for each row in joined.rows
        if truth(eval(query.filter, joined.columns, row)) == Yes
            add row to kept.rows
    let out = list of OutputRow
    if count(query.group_by) > 0 or is_aggregate(query.having) or any r in query.columns: is_aggregate(r.expr)
        set out = grouped(query, kept)
    else
        for each row in kept.rows
            add project(query, kept.columns, row) to out
    if query.distinct
        set out = distinct_rows(out)
    if count(query.order_by) > 0
        set out = sorted_rows(out, query.order_by)
    let lines = list of text
    for each r in window(out, query.limit, query.offset)
        add render(r.cells) to lines
    return lines

# resolve.c: kiểm tên một lần, rồi viết lại mọi tên cột thành "bí_danh.cột".
action prepare_query(db: Database, query: Query) -> Query
    reject NoSuchTable    if any source in query.sources: not (source.table in db.tables)
    reject NoSuchColumn   if unknown_names(db, query)
    reject Ambiguous      if ambiguous_names(db, query)
    reject MisusedAggregate if misplaced_aggregate(query)
    return qualified_query(db, query)

function unknown_names(db: Database, query: Query) -> bool
    return ai "true khi có tên cột không thuộc bảng nào trong FROM (bí danh cột kết quả dùng ở ORDER BY, GROUP BY, HAVING thì hợp lệ), hoặc ORDER BY số thứ tự vượt số cột" using db, query

function ambiguous_names(db: Database, query: Query) -> bool
    return ai "true khi có tên cột không ghi bảng mà khớp từ hai bảng trở lên" using db, query

function misplaced_aggregate(query: Query) -> bool
    return ai "true khi hàm gộp nằm trong WHERE, ON, GROUP BY, lồng trong hàm gộp khác, hoặc chỉ có ở ORDER BY của câu không gộp" using query

function qualified_query(db: Database, query: Query) -> Query
    return ai "query với mọi tên cột thành bí_danh.cột, * và bảng.* mở ra hết cột (bỏ rowid ẩn), ORDER BY và GROUP BY số thứ tự hoặc bí danh thay bằng biểu thức của cột kết quả" using db, query

action run_select(c: Connection, query: Query) -> list of text
    changes c.pager
    let ready = try prepare_query(c.db, query)
    if c.pager.state == Open
        try begin_read(c.pager)            # (13) đọc thì phải giữ khoá SHARED
    let lines = select_rows(c.db, ready)
    if c.autocommit
        try end_read(c.pager)
    return lines

# ================= 9. Câu lệnh (main.c, vdbeaux.c: autocommit và savepoint) =================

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
    let candidates = list of int
    match choose_path(table, filter)
        case ByRowid(id)
            if id in table.rows
                add id to candidates
        case ByIndex(index, key)
            set candidates = lookup(index, key, table.columns)
        case FullScan
            set candidates = ascending(keys(table.rows))   # SQLite quét theo rowid tăng dần
    let out = list of int
    for each id in candidates
        if truth(eval(filter, table.columns, table.rows[id])) == Yes
            add id to out
    return out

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
    for each index in c.db.tables[name].indexes
        try write_page(c.pager, index.root_page, empty_index_page(index.root_page))
    try finish_write(c)

function empty_index_page(pgno: int) -> PageImage
    return ai "trang lá index rỗng (kiểu 10)" using pgno

action run_create_index(c: Connection, name: text, table: text, columns: list of text, unique: bool)
    changes c.db.tables, c.db.schema_cookie, c.pager
    let root = c.pager.db_size + 1
    try create_index(c.db, name, table, columns, unique, root)
    try start_write(c)
    try write_page(c.pager, root, empty_index_page(root))
    for each index in c.db.tables[table].indexes where index.name == name
        for each entry in index.entries
            try index_insert(c.pager, root, entry)
    try finish_write(c)

action run_drop_index(c: Connection, name: text)
    changes c.db.tables, c.db.schema_cookie, c.pager
    let old_tables = c.db.tables
    try drop_index(c.db, name)
    try start_write(c)
    for each table in values(old_tables)
        for each index in table.indexes where index.name == name
            try btree_drop(c.pager, index.root_page)
    try finish_write(c)

action run_drop_table(c: Connection, name: text)
    changes c.db.tables, c.db.schema_cookie, c.pager
    reject NoSuchTable if not (name in c.db.tables)
    let table = c.db.tables[name]
    try drop_table(c.db, name)
    try start_write(c)
    try btree_drop(c.pager, table.root_page)
    for each index in table.indexes
        try btree_drop(c.pager, index.root_page)
    try finish_write(c)

# Phần chung của INSERT, UPDATE, DELETE: chỉ ghi xuống trang sau khi biết giữ thay đổi nào.
action save_rows(c: Connection, before: Table, table: Table, changed: list of int)
    changes c.db.tables, c.pager
    try start_write(c)
    for each id in changed
        if id in before.rows
            try btree_delete(c.pager, table.root_page, id)
            for each index in table.indexes
                let old_key = index_key(table.columns, index.columns, before.rows[id])
                try index_delete(c.pager, index.root_page, IndexEntry(old_key, id))
        if id in table.rows
            let bytes = make_record(table.rows[id].values)
            try btree_insert(c.pager, table.root_page, Cell(id, bytes, 0))
            for each index in table.indexes
                let key = index_key(table.columns, index.columns, table.rows[id])
                try index_insert(c.pager, index.root_page, IndexEntry(key, id))
    set c.db.tables[table.name] = table
    try finish_write(c)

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
    let out = changed
    if result.stored
        if not (result.rowid in out)
            add result.rowid to out
        for each old_id in result.replaced
            if not (old_id in out)
                add old_id to out
    return out

action run_insert(c: Connection, name: text, rows: list of list of Value, how: OnConflict) -> text
    changes c.db, c.pager, c.autocommit
    reject NoSuchTable if not (name in c.db.tables)
    let before = c.db.tables[name]
    let table = before                  # bản sao: sửa trên bản sao, xong mới gán lại
    let changed = list of int
    let failed = false
    for each input in rows
        let one = try insert_row(table, input, how)
        else Unique
            set failed = true
            stop
        else NotNull
            set failed = true
            stop
        else Check
            set failed = true
            stop
        set changed = noted(changed, one)
    let status = try end_dml(c, before, table, changed, failed, how)
    return status

# update.c: gom rowid TRƯỚC rồi mới sửa, để không gặp lại hàng vừa sửa (bài toán Halloween).
action run_update(c: Connection, name: text, sets: list of Assign, filter: Expr, how: OnConflict) -> text
    changes c.db, c.pager, c.autocommit
    reject NoSuchTable if not (name in c.db.tables)
    let before = c.db.tables[name]
    reject NoSuchColumn if not resolve_names(filter, before.columns)
    reject NoSuchColumn if any a in sets: not resolve_names(a.value, before.columns)
    reject NoSuchColumn if any a in sets: column_index(before.columns, a.column) < 0 and not is_rowid_name(a.column)
    let table = before
    let targets = matching_rowids(before, filter)
    let changed = list of int
    let written = list of int            # rowid câu này vừa ghi, không sửa lại lần nữa
    let failed = false
    # Bỏ qua hàng OrReplace đã xoá.
    for each id in targets where id in table.rows and not (id in written)
        let one = try update_row(table, id, sets, how)
        else Unique
            set failed = true
            stop
        else NotNull
            set failed = true
            stop
        else Check
            set failed = true
            stop
        if one.stored
            add one.rowid to written
            if not (id in changed)
                add id to changed
        set changed = noted(changed, one)
    let status = try end_dml(c, before, table, changed, failed, how)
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
    for each id in targets
        try remove_row(table, id)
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

# ================= 10. VDBE (vdbe.c): cách SQLite thật chạy câu lệnh =================
# Mục 9 chạy thẳng cây lệnh. SQLite thật dịch ra bytecode rồi mới chạy; đây là
# phần đó cho SELECT, để so xem S tả máy ảo có dễ đọc không.

type Opcode = OpTransaction | OpOpenRead | OpSeekRowid | OpRewind | OpColumn | OpResultRow | OpNext | OpHalt

type Instr = record
    op: Opcode
    p1: int
    p2: int
    p3: int

function compile_select(root: int, ncols: int, wanted_rowid: int?) -> list of Instr
    let code = list of Instr
    add Instr(OpTransaction, 0, 0, 0) to code
    add Instr(OpOpenRead, 0, root, ncols) to code
    let id = wanted_rowid else
        add Instr(OpRewind, 0, 0, 0) to code
        let top = count(code)
        let i = 0
        while i < ncols
            add Instr(OpColumn, 0, i, i + 1) to code
            increase i by 1
        add Instr(OpResultRow, 1, ncols, 0) to code
        add Instr(OpNext, 0, top, 0) to code
        set code[top - 1].p2 = count(code)      # bảng rỗng thì nhảy tới Halt
        add Instr(OpHalt, 0, 0, 0) to code
        return code
    add Instr(OpSeekRowid, 0, 0, id) to code     # p3: bản thật để rowid trong thanh ghi
    let seek_at = count(code) - 1
    let k = 0
    while k < ncols
        add Instr(OpColumn, 0, k, k + 1) to code
        increase k by 1
    add Instr(OpResultRow, 1, ncols, 0) to code
    set code[seek_at].p2 = count(code)          # không thấy thì nhảy tới Halt
    add Instr(OpHalt, 0, 0, 0) to code
    return code

function step(program: list of Instr, table: Table) -> list of text
    return ai "chạy từng lệnh từ pc = 0 như sqlite3VdbeExec cho tám opcode này, mỗi ResultRow thêm một dòng; OpHalt thì dừng" using program, table


# ================= 11. main =================

main
    let db = Database(map of text to Table, 0)
    let pager = Pager(Open, NoLock, 1, 1, map of int to PageImage, list of int, list of int, false)
    let c = Connection(db, pager, true, db)
    while true
        let line = io.read_line() else
            stop
        let stmt = parse(tokenize(line)) else
            io.print("syntax error")
            skip
        let out = try run(c, stmt)
        else
            io.print("error")
            skip
        for each row in out
            io.print(row)

limits
    default text max 10_000 bytes
    default list max 2_000
    default map max 1_000
