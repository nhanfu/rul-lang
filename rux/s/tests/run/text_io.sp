# text values: literals, io.read_line and io.read_all (stdin is text_io.stdin), strings.length,
# split, join, count, int with else, a text parameter and a text result, a text argument of an action
use io

function shout(s: text) -> text
    return strings.join(strings.split(s, " "), "_")

function words(s: text) -> int
    let parts = strings.split(s, " ")
    return count(parts)

function number() -> int
    let line = io.read_line() else
        return 0 - 1
    let n = int(line) else
        return 0 - 2
    return n

action measure(s: text) -> int
    reject Empty if strings.length(s) == 0
    return strings.length(s)

main
    let a = number()
    io.print("a={a}")
    let b = number()
    io.print("b={b}")
    let rest = io.read_all()
    io.print(shout(rest))
    io.print("words {words(rest)} length {strings.length(rest)}")
    let sep = "|"
    let csv = "x,y,z"
    let parts = strings.split(csv, ",")
    io.print(strings.join(parts, sep))
    io.print("count {count(parts)}")
    let m = try measure(csv)
    io.print("measured {m}")
    let tag = "ab"
    io.print("tag {tag} {strings.length(tag)}")
    io.print("quote \" and back \\ and brace \{")
    let gone = number()
    io.print("gone {gone}")
