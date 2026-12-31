use io

type Matrix = record
    rows: int check value > 0
    cols: int check value > 0
    cells: list of int

function get(m: Matrix, r: int, c: int) -> int
    return m.cells[r * m.cols + c]

function total(m: Matrix) -> int
    return sum value for value in m.cells

function row_sum(m: Matrix, r: int) -> int
    let total = 0
    let c = 0
    while c < m.cols
        increase total by get(m, r, c)
        increase c by 1
    return total

action set_cell(m: Matrix, r: int, c: int, v: int)
    changes m.cells
    require r >= 0 and r < m.rows else BadIndex
    require c >= 0 and c < m.cols else BadIndex
    set m.cells[r * m.cols + c] = v

main
    let m = Matrix(2, 3, [1, 2, 3, 4, 5, 6])
    io.print("total {total(m)}")
    io.print("row 1 {row_sum(m, 1)}")
    try set_cell(m, 5, 0, 9)
    else BadIndex
        io.print("no such cell")
