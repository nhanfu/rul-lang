# Tách từ và phân tích (tokenize.c, parse.y)

use types from "types.sp"
use expressions from "expressions.sp"


type TokenKind = Word | Number | Str | Punct | Done

type Token = record
    kind: TokenKind
    text: text
    next: int check value >= 0

# sqlite3GetToken: lấy một từ bắt đầu ở byte at.
function get_token(sql: text, at: int) -> Token
    return ai "từ bắt đầu ở vị trí at theo sqlite3GetToken: bỏ qua khoảng trắng, -- và /* */; trong chuỗi, hai dấu nháy là một; [x] `x` \"x\" là tên; hết chuỗi thì kind Done; next là vị trí ngay sau từ" using sql, at

function tokenize(sql: text) -> list of Token
    return tokens_from(sql, 0)

function tokens_from(sql: text, at: int) -> list of Token
    if at >= strings.length(sql)
        return list of Token
    let token = get_token(sql, at)
    if token.kind == Done
        return list of Token
    return [token] & tokens_from(sql, token.next)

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
