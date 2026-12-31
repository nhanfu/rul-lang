use io

# a call of a function that raises is a try, not a value: in an expression it is refused with its line
function half(n: int) -> int raises Odd
    require n % 2 == 0 else Odd
    return n / 2

function twice_half(n: int) -> int
    return half(n) + half(n)

main
    io.print("{twice_half(4)}")
