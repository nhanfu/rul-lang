# VDBE: cách SQLite thật chạy câu lệnh (vdbe.c)

use schema from "schema.sp"


# Mục 9 chạy thẳng cây lệnh. SQLite thật dịch ra bytecode rồi mới chạy; đây là
# phần đó cho SELECT, để so xem S tả máy ảo có dễ đọc không.

type Opcode = OpTransaction | OpOpenRead | OpSeekRowid | OpRewind | OpColumn | OpResultRow | OpNext | OpHalt

type Instr = record
    op: Opcode
    p1: int
    p2: int
    p3: int

function compile_select(root: int, ncols: int, wanted_rowid: int?) -> list of Instr
    let open = [Instr(OpTransaction, 0, 0, 0), Instr(OpOpenRead, 0, root, ncols)]
    let columns = [Instr(OpColumn, 0, i, i + 1) for i in range(ncols)]
    let result = [Instr(OpResultRow, 1, ncols, 0)]
    let id = wanted_rowid else
        # Rewind nhảy tới Halt khi bảng rỗng; Next nhảy về lệnh Column đầu tiên.
        let top = count(open) + 1
        let halt_at = top + count(columns) + 2
        return open & [Instr(OpRewind, 0, halt_at, 0)] & columns & result & [Instr(OpNext, 0, top, 0), Instr(OpHalt, 0, 0, 0)]
    let stop_at = count(open) + count(columns) + 2
    # p3: bản thật để rowid trong thanh ghi. Không thấy thì nhảy tới Halt.
    return open & [Instr(OpSeekRowid, 0, stop_at, id)] & columns & result & [Instr(OpHalt, 0, 0, 0)]

function step(program: list of Instr, table: Table) -> list of text
    return ai "chạy từng lệnh từ pc = 0 như sqlite3VdbeExec cho tám opcode này, mỗi ResultRow thêm một dòng; OpHalt thì dừng" using program, table
