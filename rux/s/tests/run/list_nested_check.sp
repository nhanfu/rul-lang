use io

type Size = record
    w: int check value > 0
    h: int

type Box = record
    label: text
    size: Size

type Shelf = record
    boxes: list of Box max 4

function area(s: Size) -> int
    return s.w * s.h

action grow(shelf: Shelf)
    changes shelf.boxes.size.w
    for each b in shelf.boxes
        increase b.size.w by 1

action shrink(shelf: Shelf)
    changes shelf.boxes.size.w
    for each b in shelf.boxes
        set b.size.w = b.size.w - 5

main
    let shelf = Shelf(list of Box max 4)
    add Box("a", Size(2, 3)) to shelf.boxes
    add Box("b", Size(4, 5)) to shelf.boxes
    try grow(shelf)
    io.print("{area(shelf.boxes[0].size)} {shelf.boxes[1].label}")
    set shelf.boxes[0].size = Size(7, 7)
    for each b in shelf.boxes
        if b.label == "b"
            set b.size = Size(b.size.h, b.size.w)
        io.print("{b.label} {area(b.size)} {b.size.w}")
    let total = sum area(b.size) for b in shelf.boxes
    io.print("{total}")
    if any b in shelf.boxes: b.size.w > 6
        io.print("big")
    let keep = shelf.boxes[1]
    set shelf.boxes[1] = Box("c", Size(1, 1))
    io.print("{keep.label} {keep.size.w} {shelf.boxes[1].label}")
    try shrink(shelf)
    io.print("unreachable")
