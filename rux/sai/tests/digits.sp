# the number of decimal digits of n: one ai hole, the rest is plain S
use io

function digits(n: int) -> int
    return ai "the number of decimal digits of n (n is at most 18 digits; 0 has 1 digit); use if tests, no loop, no recursion"

main
    io.print("{digits(0)}")
    io.print("{digits(7)}")
    io.print("{digits(12345)}")
