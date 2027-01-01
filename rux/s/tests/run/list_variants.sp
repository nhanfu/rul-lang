use io

type C = A(x: int, t: text) | B

type L = record
    name: text
    c: C
    flag: bool

function pick(cs: list of C) -> C
    return cs[count(cs) - 1]

function make() -> list of L
    let out = list of L
    add L("k", B, 1 == 1) to out
    add L("m", A(15, "hi"), 1 == 2) to out
    return out

function show(c: C) -> text
    match c
        case A(x, t)
            return "{x} {t}"
        case B
            return "b"
    return "?"

main
    let cs = [B, A(20, "z")]
    io.print(show(pick(cs)))
    let ls = make()
    for each l in ls
        io.print("{l.name} {show(l.c)} {l.flag}")
    let ms = ls
    io.print(show(ms[1].c))
    if count(cs) in [1, 2]
        io.print("ok")
