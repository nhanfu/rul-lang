# require with no else Name: there is no error code to return, so it is refused with its line
function half(n: int) -> int raises Odd
    require n % 2 == 0
    return n / 2

main
    io.print("{half(4)}")
