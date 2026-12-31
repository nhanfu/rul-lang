# the ai holes of a file: a return in a function (text, map, list with max), a return in an action,
# a let and an if (no type for them), escapes in the text, and a file with no hole
type Book = record
    title: text
    copies: int check value >= 0

function suggest(typed: text) -> text
    return ai "the title the user most likely meant" using typed

function quote(typed: text) -> text
    return ai "say \"hi\" to the \\ user {typed}" using typed

function counts(n: int) -> map of text to int
    return ai "a map of the counts for n"

function firsts(n: int) -> list of int max 5
    let x = ai "a guess"
    if ai "is it big" using n
        return firsts(n)
    return ai "the list"

action pick(b: Book) -> int
    reject Bad if b.copies < 0
    return ai "pick a number"

main
    let t = suggest("x")
    io.print("{t}")
