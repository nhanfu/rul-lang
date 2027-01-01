use io

type Board = record
    cells: list of list of bool max 3 max 3
    tags: list of list of text max 2 max 2

action mark(b: Board, r: int, c: int)
    changes b.cells
    require b.cells[r][c] == false else Taken
    set b.cells[r][c] = true

action grow(b: Board, t: text)
    changes b.tags
    add t to b.tags[0]

main
    let b = Board(list of list of bool max 3 max 3, list of list of text max 2 max 2)
    let i = 0
    while i < 3
        add [false, false, false] to b.cells
        increase i by 1
    add list of text max 2 to b.tags
    try mark(b, 1, 2)
    try mark(b, 1, 2)
    else Taken
        io.print("taken")
    try grow(b, "x")
    try grow(b, "y")
    try grow(b, "z")
    else Full
        io.print("full")
    io.print("{b.cells[1][2]} {b.cells[0][0]} {b.tags[0][1]} {count(b.tags[0])}")
    let copy = b
    set copy.cells[0][0] = true
    let row = b.tags[0]
    set row[0] = "changed"
    io.print("{b.cells[0][0]} {copy.cells[0][0]} {copy.cells[1][2]} {b.tags[0][0]} {row[0]}")
    for each r in b.cells
        io.print("{r[0]} {r[2]}")
    for each x in b.tags[0]
        io.print(x)
