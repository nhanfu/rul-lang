# SELECT (select.c, resolve.c, func.c)

use types from "types.sp"
use expressions from "expressions.sp"
use parsing from "parsing.sp"
use schema from "schema.sp"
use paging from "paging.sp"
use statements from "statements.sp"


# Kết quả trung gian: tên cột đầy đủ "bí_danh.cột" và các hàng.
type Relation = record
    columns: list of ColumnDef
    rows: list of Row

# Thêm bí danh vào tên cột, và một cột rowid ẩn cho mỗi bảng.
function qualified(columns: list of ColumnDef, alias: text) -> list of ColumnDef
    let hidden = ColumnDef("{alias}.rowid", "INTEGER", false, false, false, Null, Binary)
    return [renamed(c, "{alias}.{c.name}") for c in columns] & [hidden]

function renamed(column: ColumnDef, name: text) -> ColumnDef
    let out = column
    set out.name = name
    return out

function scan(db: Database, source: Source) -> Relation
    let table = db.tables[source.table]
    let rows = [with_rowid(table.rows[id]) for id in ascending(keys(table.rows))]
    return Relation(qualified(table.columns, source.alias), rows)

function with_rowid(row: Row) -> Row
    return Row(row.rowid, row.values & [Int(row.rowid)])

function glue(a: Row, b: Row) -> Row
    return Row(0, a.values & b.values)

function null_row(columns: list of ColumnDef) -> Row
    return Row(0, [Null for c in columns])

# Vòng lặp lồng. ON quyết định hàng nào khớp; LEFT JOIN giữ hàng trái không khớp, bên phải toàn Null.
function join(left: Relation, right: Relation, kind: JoinKind, on: Expr) -> Relation
    tune "bảng trong có index khớp điều kiện ON thì tra index thay vì quét; chọn thứ tự bảng như where.c (chỉ inner join được đổi thứ tự)"
    let columns = left.columns & right.columns
    let rows = [row for a in left.rows for row in joined_with(a, right, kind, columns, on)]
    return Relation(columns, rows)

# Các hàng ghép được với một hàng bên trái. LEFT JOIN không khớp gì thì ra một hàng, bên phải toàn Null.
function joined_with(a: Row, right: Relation, kind: JoinKind, columns: list of ColumnDef, on: Expr) -> list of Row
    let matches = [glue(a, b) for b in right.rows where truth(eval(on, columns, glue(a, b))) == Yes]
    if count(matches) == 0 and kind == LeftOuter
        return [glue(a, null_row(right.columns))]
    return matches

# Bắt đầu từ một hàng rỗng, nên SELECT không có FROM cũng ra một hàng.
function from_clause(db: Database, sources: list of Source) -> Relation
    return join_each(db, Relation(list of ColumnDef, [Row(0, list of Value)]), sources)

# Ghép lần lượt từ trái sang phải.
function join_each(db: Database, done: Relation, sources: list of Source) -> Relation
    if count(sources) == 0
        return done
    let source = sources[0]
    return join_each(db, join(done, scan(db, source), source.kind, source.on), sources.from(1))

# min và max hai đối số trở lên là hàm thường, không phải hàm gộp.
function is_aggregate(e: Expr) -> bool
    return ai "true khi e có lời gọi count, sum, total, avg, group_concat, hoặc min, max với đúng một đối số" using e

function extreme(name: text, present: list of Value, collation: Collation) -> Value
    let best = first v in present where all w in present: wins(name, compare(v, w, collation)) else return Null
    return best

function wins(name: text, order: int) -> bool
    if name == "min"
        return order <= 0
    return order >= 0

# func.c. Null bị bỏ qua. sum của rỗng là Null, total của rỗng là 0.0.
# count(*) đếm mọi hàng: đầu vào là Int(1) cho mỗi hàng. Chưa có count(DISTINCT x).
function aggregate(name: text, inputs: list of Value, collation: Collation) -> Value
    let present = [v for v in inputs where v != Null]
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

# Hai khoá nhóm bằng nhau khi bằng từng cột theo collation của biểu thức. Null bằng Null.
function same_key(a: list of Value, b: list of Value, collations: list of Collation) -> bool
    return all i in range(count(a)): compare(a[i], b[i], collations[i]) == 0

function distinct_keys(all_keys: list of list of Value, collations: list of Collation) -> list of list of Value
    return ai "bỏ khoá trùng (theo same_key), giữ thứ tự gặp đầu tiên" using all_keys, collations

function group_key(group_by: list of Expr, columns: list of ColumnDef, row: Row) -> list of Value
    return [eval(e, columns, row) for e in group_by]

function make_groups(input: Relation, group_by: list of Expr) -> list of Group
    if count(group_by) == 0
        return [Group(list of Value, input.rows)]     # đúng một nhóm, kể cả khi không có hàng: count(*) = 0
    let collations = [term_collation(e) for e in group_by]
    let found = distinct_keys([group_key(group_by, input.columns, row) for row in input.rows], collations)
    return [Group(k, [row for row in input.rows where same_key(group_key(group_by, input.columns, row), k, collations)]) for k in found]

# Cột không nằm trong hàm gộp lấy từ một hàng của nhóm.
function representative(query: Query, columns: list of ColumnDef, rows: list of Row) -> Row
    if count(rows) == 0
        return null_row(columns)
    return ai "nếu câu lệnh có đúng một min() hoặc max() thì hàng đạt giá trị đó, không thì một hàng bất kỳ của nhóm" using query, columns, rows

type OutputRow = record
    cells: list of Value
    sort_key: list of Value

function project(query: Query, columns: list of ColumnDef, row: Row) -> OutputRow
    let cells = [eval(r.expr, columns, row) for r in query.columns]
    let sort_key = [eval(t.expr, columns, row) for t in query.order_by]
    return OutputRow(cells, sort_key)

# Câu lệnh của một nhóm: mọi hàm gộp đã thành giá trị.
function for_group(query: Query, columns: list of ColumnDef, rows: list of Row) -> Query
    let out = query
    set out.columns = [ResultColumn(with_aggregates(r.expr, columns, rows), r.name) for r in query.columns]
    set out.order_by = [OrderTerm(with_aggregates(t.expr, columns, rows), t.descending, t.nulls_last) for t in query.order_by]
    set out.having = with_aggregates(query.having, columns, rows)
    return out

function grouped(query: Query, input: Relation) -> list of OutputRow
    return [row for g in make_groups(input, query.group_by) for row in group_output(query, input.columns, g)]

# Một nhóm ra một hàng, HAVING sai thì không ra hàng nào.
function group_output(query: Query, columns: list of ColumnDef, g: Group) -> list of OutputRow
    let row = representative(query, columns, g.rows)
    let ready = for_group(query, columns, g.rows)
    if truth(eval(ready.having, columns, row)) == Yes
        return [project(ready, columns, row)]
    return list of OutputRow

# Âm nghĩa là a đứng trước b. NULLS FIRST/LAST không bị DESC đảo lại.
function order_of(a: OutputRow, b: OutputRow, terms: list of OrderTerm) -> int
    let i = first i in range(count(terms)) where term_order(terms[i], a.sort_key[i], b.sort_key[i]) != 0 else return 0
    return term_order(terms[i], a.sort_key[i], b.sort_key[i])

function term_order(term: OrderTerm, x: Value, y: Value) -> int
    if x == Null and y != Null
        if term.nulls_last
            return 1
        return 0 - 1
    if y == Null and x != Null
        if term.nulls_last
            return 0 - 1
        return 1
    let order = compare(x, y, term_collation(term.expr))
    if term.descending
        return 0 - order
    return order

function term_collation(e: Expr) -> Collation
    return ai "collation của cột nếu e là cột, không thì Binary" using e

function sorted_rows(rows: list of OutputRow, terms: list of OrderTerm) -> list of OutputRow
    tune "thứ tự index đã đúng ORDER BY thì khỏi sắp; có LIMIT thì chỉ giữ số hàng cần (sorter của select.c)"
    return ai "sắp rows ổn định theo order_of" using rows, terms

function distinct_rows(rows: list of OutputRow) -> list of OutputRow
    return ai "bỏ hàng có cells bằng một hàng đứng trước (theo collation của cột, Null bằng Null)" using rows

# offset âm coi như 0, limit âm là lấy hết.
function window(rows: list of OutputRow, limit: int, offset: int) -> list of OutputRow
    let rest = [rows[i] for i in range(count(rows)) where i >= offset]
    return [rest[i] for i in range(count(rest)) where limit < 0 or i < limit]

function render(cells: list of Value) -> text
    return ai "các giá trị nối bằng |, Null in ra rỗng, như shell sqlite3" using cells

# sqlite3Select: FROM, WHERE, GROUP BY và hàm gộp, HAVING, cột kết quả, DISTINCT, ORDER BY, LIMIT.
function select_rows(db: Database, query: Query) -> list of text
    let joined = from_clause(db, query.sources)
    let kept = Relation(joined.columns, [row for row in joined.rows where truth(eval(query.filter, joined.columns, row)) == Yes])
    let out = list of OutputRow
    if count(query.group_by) > 0 or is_aggregate(query.having) or any r in query.columns: is_aggregate(r.expr)
        set out = grouped(query, kept)
    else
        set out = [project(query, kept.columns, row) for row in kept.rows]
    if query.distinct
        set out = distinct_rows(out)
    if count(query.order_by) > 0
        set out = sorted_rows(out, query.order_by)
    return [render(r.cells) for r in window(out, query.limit, query.offset)]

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
