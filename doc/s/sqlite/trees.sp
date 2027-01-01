# B-tree (btree.c, btreeInt.h)

use schema from "schema.sp"
use paging from "paging.sp"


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
    if node.leaf
        return node
    let below = try seek(pager, child_for(node, rowid), rowid)
    return below

# rowid <= khoá của cell thì đi xuống con của cell đó; lớn hơn mọi khoá thì đi con phải.
function child_for(node: Node, rowid: int) -> int
    let cell = first c in node.cells where rowid <= c.rowid else return node.right_child
    return cell.child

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
