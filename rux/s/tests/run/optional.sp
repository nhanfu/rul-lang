use io
use strings

type Command = Add(title: text) | Done(id: int) | Show | Quit

type P = record
    x: int
    name: text

function parse(line: text) -> Command?
    let words = strings.split(line, " ")
    require count(words) > 0 and words[0] != "" else none
    if words[0] == "add"
        return Add(strings.join(words.from(1), " "))
    if words[0] == "done" and count(words) == 2
        let id = int(words[1]) else return none
        return Done(id)
    if words[0] == "show"
        return Show
    if words[0] == "quit"
        return Quit
    return none

function find(n: int) -> P?
    require n > 0 else none
    return P(n, "p{n}")

action buy(stock: list of int max 3, i: int) -> money
    changes stock
    reject Empty if stock[i] == 0
    decrease stock[i] by 1
    return 2.50

action twice(stock: list of int max 3)
    changes stock
    buy(stock, 0)
    buy(stock, 0)

main
    while true
        let line = io.read_line() else stop
        let c = parse(line) else
            io.print("unknown command")
            skip
        match c
            case Add(title)
                io.print("add [{title}]")
            case Done(id)
                io.print("done {id}")
            case Show
                io.print("show")
            case Quit
                stop
    let p = find(3) else return 1
    io.print("{p.x} {p.name}")
    let q = find(0) else
        io.print("none")
        let s = [3, 1]
        try twice(s)
        let paid = try buy(s, 0)
        else Empty
            return 7
        io.print("paid {paid} left {s[0]}")
        try twice(s)
        else Empty
            io.print("empty {s[0]}")
        return 2
    io.print("no")
