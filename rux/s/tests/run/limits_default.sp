use io

type B = record
    title: text
    tags: list of text

action tag(b: B, t: text)
    changes b.tags
    add t to b.tags

action put(m: map of text to int, k: text)
    changes m
    add 1 to m at k

limits
    default text max 1_0 bytes
    default list max 2
    default map max 2

main
    let b = B("short", list of text)
    try tag(b, "a")
    try tag(b, "b")
    try tag(b, "c")
    else Full
        io.print("tags full")
    let m = map of text to int
    try put(m, "a")
    try put(m, "b")
    try put(m, "a")
    try put(m, "c")
    else Full
        io.print("map full")
    io.print("{count(b.tags)} {count(m)}")
    let xs = list of int
    add 1 to xs
    add 2 to xs
    let c = B("this title is too long", list of text)
