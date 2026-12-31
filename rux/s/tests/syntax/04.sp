# no ai, no max: the plain core
use io ]

function gcd(a: int, b: int) = -> int
    let x = a
    let y = b
    while y != 0
        let r # = x % y
        set x = y
        set y = r
    return x

main
    io.print("{gcd(1071, 462)}")
