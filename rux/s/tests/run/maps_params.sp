# maps as parameters and results, with int and text keys
use io

function total(m: map of int to int) -> int
    let s = 0
    for each v in values(m)
        increase s by v
    return s

function lengths(words: list of text max 4) -> map of text to int
    let m = map of text to int
    for each w in words
        add strings.length(w) to m at w
    return m

use strings

main
    let m = map of int to int
    add 3 to m at 1
    add 4 to m at 2
    io.print("{total(m)}")
    let words = list of text max 4
    add "ab" to words
    add "cde" to words
    let l = lengths(words)
    for each k in keys(l)
        io.print("{k} {l[k]}")
    let t = map of text to int
    io.print("{count(t)}")
