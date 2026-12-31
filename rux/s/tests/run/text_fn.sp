# text parameters and results: a function builds a text from an int part, takes a text and returns
# it joined, takes two texts and returns a length; the texts are passed on from main
use io

function label(n: int) -> text
    return "n={n}"

function twice(s: text) -> text
    let joined = "{s}{s}"
    return joined

function longer(a: text, b: text) -> int
    return strings.length(a) + strings.length(b)

main
    let t = label(7)
    io.print(t)
    io.print(twice("ab"))
    io.print(twice(label(0 - 2)))
    io.print("{longer(t, "xyz")}")
