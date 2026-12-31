use io

# require in a function that does not raise: it has no error to return, so it is refused with its line
function half(n: int) -> int
    require n % 2 == 0 else Odd
    return n / 2

main
    io.print("{half(4)}")
