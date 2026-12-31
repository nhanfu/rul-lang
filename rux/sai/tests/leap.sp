# a Gregorian leap year gives 1, any other year 0: one ai hole in a function
use io

function is_leap(year: int) -> int
    return ai "1 if year is a leap year in the Gregorian calendar, else 0; no loop, no recursion"

main
    io.print("{is_leap(2000)}")
    io.print("{is_leap(1900)}")
    io.print("{is_leap(2024)}")
    io.print("{is_leap(2023)}")
