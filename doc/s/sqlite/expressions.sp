# Biểu thức (expr.c, vdbe.c, vdbeaux.c)

use types from "types.sp"
use parsing from "parsing.sp"
use schema from "schema.sp"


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
    let found = first i in range(count(columns)) where upper(columns[i].name) == upper(name) else return 0 - 1
    return found

function is_rowid_name(name: text) -> bool
    let n = upper(name)
    return n == "ROWID" or n == "OID" or n == "_ROWID_"

# Vị trí cột INTEGER PRIMARY KEY, -1 nếu bảng không có. Chỉ đúng chữ "INTEGER" mới tính.
function rowid_column(columns: list of ColumnDef) -> int
    let found = first i in range(count(columns)) where columns[i].primary_key and upper(columns[i].declared) == "INTEGER" else return 0 - 1
    return found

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
