use io

type Matrix = record
    rows: int check value > 0
    cols: int check value > 0
    cells: list of int
    invariant count(cells) == rows * cols

function get(m: Matrix, r: int, c: int) -> int raises BadIndex
    require r >= 0 and r < m.rows else BadIndex
    require c >= 0 and c < m.cols else BadIndex
    return m.cells[r * m.cols + c]

function total(m: Matrix) -> int
    return sum value for value in m.cells

function row_sum(m: Matrix, r: int) -> int raises BadIndex
    let total = 0
    let c = 0
    while c < m.cols
        let g = try get(m, r, c)
        increase total by g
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
    let r1 = try row_sum(m, 1)
    else BadIndex
        io.print("no row 1")
        return 1
    io.print("row 1 {r1}")
    try set_cell(m, 5, 0, 9)
    else BadIndex
        io.print("no such cell")
