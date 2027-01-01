# a sum of money is money: it is not set into an int
use io

type R = record
    p: money

main
    let a = [R(1.00)]
    let n = 1
    set n = sum r.p for r in a
    io.print("{n}")
