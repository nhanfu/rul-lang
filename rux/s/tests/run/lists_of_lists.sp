use io

type Board = record
    cells: list of list of int max 3 max 4

action put(b: Board, r: int, c: int, v: int)
    changes b.cells
    set b.cells[r][c] = v

main
    let g = list of list of int max 3 max 4
    add [1, 2] to g
    let r = list of int max 3
    add 4 to r
    add r to g
    add list of int max 3 to g
    add 9 to g[2]
    add 8 to g[2]
    io.print("{count(g)} {count(g[0])} {count(g[1])} {count(g[2])}")
    io.print("{g[0][1]} {g[1][0]} {g[2][1]}")
    set g[0][0] = 10
    increase g[0][1] by 5
    decrease g[1][0] by 1
    for each row in g
        var_sum(row)
    set g[1] = g[0]
    set g[2] = [7, 7, 7]
    io.print("{g[1][0]} {g[1][1]} {count(g[2])}")
    let n = sum count(row) for row in g
    io.print("{n}")

function var_sum(row: list of int max 3) -> int
    let s = sum x for x in row
    io.print("row {count(row)} {s}")
    return s
