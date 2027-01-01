use io

type Color = Red | Green | Blue

type Box = record
    c: Color
    n: int

type Token = record
    kind: Color
    len: int

function next(c: Color) -> Color
    if c == Red
        return Green
    match c
        case Green
            return Blue
        case Blue
            return Red
    return Red

main
    let c = Red
    set c = next(c)
    let b = Box(c, 1)
    set b.c = next(b.c)
    io.print("{c} {b.c} {next(b.c)} {Green}")
    let ts = list of Token max 4
    add Token(Red, 1) to ts
    add Token(Blue, 2) to ts
    add Token(next(Red), 3) to ts
    for each t in ts where t.kind != Blue
        io.print("{t.kind} {t.len}")
    let cs = list of Color max 4
    add Blue to cs
    add c to cs
    for each x in cs
        match x
            case Red
                io.print("r")
            case Green
                io.print("g")
            case Blue
                io.print("b")
    let s = "is {next(c)}!"
    io.print(s)
