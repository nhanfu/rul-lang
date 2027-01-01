# remove k from m: the entry goes, the rest keep their order; a missing key changes nothing
use io

type Item = record
    name: text
    qty: int

action drop(m: map of text to int, k: text)
    changes m
    remove k from m

main
    let m = map of text to int
    add 1 to m at "a"
    add 2 to m at "b"
    add 3 to m at "c"
    remove "b" from m
    remove "zz" from m
    for each k in keys(m)
        io.print("{k} {m[k]}")
    io.print("{count(m)} {"b" in m}")
    add 5 to m at "b"
    drop(m, "a")
    for each k in keys(m)
        io.print("{k} {m[k]}")
    let s = map of int to Item
    add Item("nut", 3) to s at 1
    add Item("bolt", 4) to s at 2
    remove 1 from s
    io.print("{count(s)} {s[2].name} {s[2].qty}")
