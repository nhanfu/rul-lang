# Giá trị và cách mã hoá bản ghi (vdbemem.c, build.c, vdbeaux.c, util.c)

const MAX_ROWID = 9223372036854775807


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
