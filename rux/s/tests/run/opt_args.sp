use io
use strings

function parse(line: text) -> int?
    require strings.length(line) > 0 else none
    return strings.length(line)

main
    while true
        let n = parse(io.read_line()) else
            io.print("end or empty")
            stop
        io.print("len {n}")
    let k = int("42") else return 1
    io.print("{k}")
    let m = parse(strings.char_at("abc", 1)) else return 2
    io.print("{m}")
