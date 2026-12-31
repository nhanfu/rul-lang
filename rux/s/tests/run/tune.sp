# tune: the leading line of a function; it is kept as a comment and the code is the reference
use io

function gcd(a: int, b: int) -> int
    tune "a binary gcd may be faster; the result must not change"
    tune "the arguments are small"
    let x = a
    let y = b
    while y != 0
        let r = x % y
        set x = y
        set y = r
    return x

main
    io.print("{gcd(1071, 462)}")
