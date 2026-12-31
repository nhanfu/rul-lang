# lists of text: a local list, add of a text literal and of a text with parts, count, for each with
# a text loop variable, a list of text as a parameter and a result count in a function, and a list of
# records with a text field (add, for each)
use io

type Tag = record
    label: text
    weight: int

function show(xs: list of text, sep: text) -> int
    for each x in xs
        io.print("[{x}]{sep}")
    return count(xs) + 1

main
    let names = list of text
    add "ann" to names
    add "ben{count(names)}" to names
    for each n in names
        io.print("{n}")
    io.print("{count(names)}")
    let k = show(names, ",")
    io.print("{k}")
    let tags = list of Tag
    add Tag("hot", 2) to tags
    for each t in tags
        io.print("{t.label}{t.weight}")
    let empty = list of text
    io.print("{count(empty)}")
