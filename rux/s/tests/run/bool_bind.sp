# a bool bound by a match payload, a for each, an optional and an action result is a condition and prints as a bool
use io

type V = W(b: bool, n: int) | Z

type R = record
    ok: bool

function yes() -> bool
    return true

function maybe(n: int) -> bool?
    require n > 0 else none
    return false

action act(r: R) -> bool
    changes r
    set r.ok = not r.ok
    return r.ok

main
    let a = W(true, 1)
    match a
        case W(b, n)
            if b
                io.print("payload {b} {n}")
        case Z
            io.print("z")
    let m = map of int to bool
    add yes() to m at 1
    for each x in values(m)
        if x
            io.print("value {x}")
    let bs = [false, true]
    for each x in bs where x
        io.print("item {x}")
    if all x in bs: x or not x
        io.print("all")
    if bs[1] and m[1] and yes()
        io.print("index")
    let o = maybe(1) else return 1
    if not o
        io.print("opt {o}")
    let r = R(false)
    let z = try act(r)
    else
        return 2
    if z and r.ok
        io.print("act {z}")
    let n = m[1]
    while n
        io.print("while {n}")
        set n = false
