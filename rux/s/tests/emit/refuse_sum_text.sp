# a sum adds numbers
use io

type R = record
    s: text

main
    let a = [R("x")]
    io.print("{sum r.s for r in a}")
