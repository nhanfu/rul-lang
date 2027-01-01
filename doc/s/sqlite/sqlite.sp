# SQLite rút gọn, viết bằng S. Theo mã nguồn sqlite/sqlite 3.56.0 (thư mục src/).
# Phạm vi: bảng rowid, CREATE TABLE, INSERT (5 cách xử lý trùng), SELECT ... WHERE,
# BEGIN / COMMIT / ROLLBACK, rollback journal. Không có: index phụ, join, trigger, WAL.
# Đây là bản để review, chưa chạy được.
#
# Cách đọc:
#   câu lệnh S thường   luật đã chốt, AI phải giữ đúng
#   ai "..."            đoạn khó, nhờ AI viết từ mã C ghi ở chú thích ngay trên
#   extern              việc của hệ điều hành (đọc ghi file, khoá, số ngẫu nhiên)
#
# Mục lục: 1 kiểu giá trị, 2 tách từ và phân tích, 3 bảng và ràng buộc,
#          4 mã hoá bản ghi, 5 pager và transaction, 6 B-tree, 7 câu lệnh, 8 VDBE, 9 main.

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


# ================= 2. Tách từ và phân tích (tokenize.c, parse.y) =================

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

type CompareOp = Eq | Ne | Lt | Le | Gt | Ge

# WHERE chỉ là các điều kiện nối bằng AND.
type Term = record
    column: text
    op: CompareOp
    value: Value

type ColumnDef = record
    name: text
    declared: text              # tên kiểu người dùng viết, ví dụ "INTEGER", "VARCHAR(10)"
    not_null: bool
    unique: bool
    primary_key: bool
    default_value: Value

type Stmt = CreateTable(name: text, columns: list of ColumnDef) | Insert(table: text, rows: list of list of Value, how: OnConflict) | Select(table: text, columns: list of text, terms: list of Term) | Begin(mode: LockMode) | Commit | Rollback

# parse.y là văn phạm LALR hơn 2.000 dòng. S không viết được văn phạm nên để AI.
function parse(tokens: list of Token) -> Stmt?
    return ai "cây lệnh của tập con CREATE TABLE, INSERT [OR ...] VALUES, SELECT cột FROM bảng [WHERE a op x AND ...], BEGIN [DEFERRED|IMMEDIATE|EXCLUSIVE], COMMIT, ROLLBACK theo parse.y; sai cú pháp thì none" using tokens


# ================= 3. Bảng và ràng buộc (build.c, insert.c) =================

type Row = record
    rowid: int
    values: list of Value

type Table = record
    name: text
    root_page: int check value >= 2     # trang 1 là sqlite_schema
    columns: list of ColumnDef
    rows: map of int to Row             # mô hình: rowid -> hàng. Cách lưu trên trang ở mục 6.

type Database = record
    tables: map of text to Table
    schema_cookie: int check value >= 0

extern function os_random() -> int
    from c "libsqlite_os.so"
    ensure result >= 1

# sqlite3EndTable (build.c)
action create_table(db: Database, name: text, columns: list of ColumnDef, root: int)
    changes db.tables, db.schema_cookie
    reject TableExists     if name in db.tables
    reject NoColumns       if count(columns) == 0
    reject TooManyColumns  if count(columns) > 2_000
    reject DuplicateColumn if has_duplicate_name(columns)
    reject ReservedName    if is_reserved(name)
    add Table(name, root, columns, map of int to Row) to db.tables at name
    increase db.schema_cookie by 1       # câu lệnh đã biên dịch trước đó phải biên dịch lại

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

function conflicting_rows(table: Table, row: Row) -> list of int
    let found = list of int
    for each old_row in values(table.rows)
        if old_row.rowid == row.rowid or breaks_unique(table.columns, old_row, row)
            add old_row.rowid to found
    return found

# Hai Null không trùng nhau trong UNIQUE.
function breaks_unique(columns: list of ColumnDef, a: Row, b: Row) -> bool
    return ai "true khi có một cột unique mà a và b cùng giá trị khác Null" using columns, a, b

type Inserted = record
    stored: bool                        # false khi OrIgnore bỏ qua hàng
    rowid: int
    replaced: list of int               # các hàng OrReplace đã xoá

# Một hàng của INSERT (sqlite3Insert).
action insert_row(table: Table, input: list of Value, how: OnConflict) -> Inserted
    changes table.rows
    reject WrongValueCount if count(input) != count(table.columns)
    let row_values = list of Value
    let rowid = 0
    let given = false                   # người dùng có cho rowid không
    let pk_at = 0 - 1
    let i = 0
    while i < count(input)
        let column = table.columns[i]
        let v = apply_affinity(input[i], affinity_of(column.declared))
        # Chỉ đúng chữ "INTEGER PRIMARY KEY" mới là rowid; "INT PRIMARY KEY" thì không.
        if column.primary_key and upper(column.declared) == "INTEGER"
            set pk_at = i
            match v
                case Int(n)
                    set rowid = n
                    set given = true
                case Null
                    set given = false
                case Real(r)
                    reject Mismatch
                case Text(s)
                    reject Mismatch
                case Blob(b)
                    reject Mismatch
        else
            let filled = fill_not_null(column, v, how) else
                if how == OrIgnore
                    return Inserted(false, 0, list of int)
                reject NotNull
            set v = filled
        add v to row_values
        increase i by 1
    if not given
        let fresh = try new_rowid(table)
        set rowid = fresh
    if pk_at >= 0
        set row_values[pk_at] = Int(rowid)
    let row = Row(rowid, row_values)
    let clashes = conflicting_rows(table, row)
    if count(clashes) > 0
        if how == OrIgnore
            return Inserted(false, 0, list of int)
        reject Unique if how != OrReplace
        for each old_id in clashes
            remove old_id from table.rows
    add row to table.rows at rowid
    ensure rowid in table.rows else Corrupt
    return Inserted(true, rowid, clashes)


# ================= 4. Mã hoá bản ghi (vdbeaux.c, util.c) =================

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


# ================= 5. Pager và transaction (pager.c, os.h) =================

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


# ================= 6. B-tree (btree.c, btreeInt.h) =================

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


# ================= 7. Câu lệnh (main.c, vdbeaux.c: autocommit và savepoint) =================

type Connection = record
    db: Database
    pager: Pager
    autocommit: bool
    saved: Database          # ảnh chụp lúc BEGIN. SQLite thật không chép mà dựa vào journal.

function matches(columns: list of ColumnDef, row: Row, terms: list of Term) -> bool
    return ai "true khi hàng thoả mọi điều kiện; so sánh theo thứ tự Null < số < chữ < blob, và so với Null thì sai (sqlite3MemCompare)" using columns, row, terms

# where.c rút gọn: "rowid = n" thì tìm thẳng, còn lại quét cả bảng.
function rowid_lookup(terms: list of Term) -> int?
    for each t in terms
        if upper(t.column) == "ROWID" and t.op == Eq
            match t.value
                case Int(n)
                    return n
                case Null
                    return none
                case Real(r)
                    return none
                case Text(s)
                    return none
                case Blob(b)
                    return none
    return none

function select_rows(table: Table, terms: list of Term) -> list of Row
    let out = list of Row
    let wanted = rowid_lookup(terms) else
        for each row in values(table.rows)
            if matches(table.columns, row, terms)
                add row to out
        return out
    if wanted in table.rows
        if matches(table.columns, table.rows[wanted], terms)
            add table.rows[wanted] to out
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

action run_create(c: Connection, name: text, columns: list of ColumnDef)
    changes c.db.tables, c.db.schema_cookie, c.pager
    let root = c.pager.db_size + 1
    try create_table(c.db, name, columns, root)
    try start_write(c)
    try write_page(c.pager, root, encode_page(Node(root, true, list of Cell, 0)))
    try finish_write(c)

# INSERT nhiều hàng. OrIgnore và OrReplace tự xử lý hàng trùng trong insert_row.
# Khi một hàng báo lỗi:
#   OrFail       giữ các hàng trước đó
#   OrRollback   huỷ cả transaction
#   còn lại      bỏ cả câu
action run_insert(c: Connection, name: text, rows: list of list of Value, how: OnConflict) -> text
    changes c.db, c.pager, c.autocommit
    reject NoSuchTable if not (name in c.db.tables)
    let table = c.db.tables[name]          # bản sao: sửa trên bản sao, xong mới gán lại
    let added = list of int
    let removed = list of int
    let failed = false
    for each input in rows
        let one = try insert_row(table, input, how)
        else
            set failed = true
            stop
        if one.stored
            add one.rowid to added
            for each old_id in one.replaced
                add old_id to removed
    if failed and how == OrRollback and not c.autocommit
        try rollback(c)
        return "constraint failed"
    if failed and how != OrFail
        return "constraint failed"
    try save_rows(c, table, added, removed)
    if failed
        return "constraint failed"
    return "ok"

# Chỉ ghi xuống trang sau khi biết giữ hàng nào.
action save_rows(c: Connection, table: Table, added: list of int, removed: list of int)
    changes c.db.tables, c.pager
    try start_write(c)
    for each old_id in removed
        try btree_delete(c.pager, table.root_page, old_id)
    for each id in added
        if id in table.rows
            let bytes = make_record(table.rows[id].values)
            try btree_insert(c.pager, table.root_page, Cell(id, bytes, 0))
    set c.db.tables[table.name] = table
    try finish_write(c)

action run_select(c: Connection, name: text, columns: list of text, terms: list of Term) -> list of text
    changes c.pager
    reject NoSuchTable if not (name in c.db.tables)
    if c.pager.state == Open
        try begin_read(c.pager)            # (13) đọc thì phải giữ khoá SHARED
    let out = list of text
    for each row in select_rows(c.db.tables[name], terms)
        add render(c.db.tables[name].columns, columns, row) to out
    if c.autocommit
        try end_read(c.pager)
    return out

action run(c: Connection, stmt: Stmt) -> list of text
    changes c
    let out = list of text
    match stmt
        case CreateTable(name, columns)
            try run_create(c, name, columns)
        case Insert(table, rows, how)
            let status = try run_insert(c, table, rows, how)
            if status != "ok"
                add status to out
        case Select(table, columns, terms)
            let found = try run_select(c, table, columns, terms)
            set out = found
        case Begin(mode)
            try begin_txn(c, mode)
        case Commit
            try commit(c)
        case Rollback
            try rollback(c)
    return out

function render(columns: list of ColumnDef, wanted: list of text, row: Row) -> text
    return ai "các cột được chọn của hàng (* là tất cả), nối bằng |, Null in ra rỗng, như shell sqlite3" using columns, wanted, row


# ================= 8. VDBE (vdbe.c): cách SQLite thật chạy câu lệnh =================
# Mục 7 chạy thẳng cây lệnh. SQLite thật dịch ra bytecode rồi mới chạy; đây là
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


# ================= 9. main =================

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
