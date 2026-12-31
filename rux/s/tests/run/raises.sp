use io

# functions that raise: require ... else Name gives the error (a require in a loop returns from
# there), callers take it with try, and an error with no else block goes on to the caller. The
# callers are a function that raises, a function that handles the error, and main.

type Pair = record
    lo: int
    hi: int

function half(n: int) -> int raises Odd
    require n % 2 == 0 else Odd
    return n / 2

function halves(n: int) -> Pair raises Odd
    let h = try half(n)
    return Pair(h, h + 1)

function quarter(n: int) -> int raises Odd
    let h = try half(n)
    let q = try half(h)
    return q

function report(n: int) -> int raises Odd
    let q = try quarter(n)
    io.print("quarter {n} is {q}")
    return q

function pair_show(n: int) -> int raises Odd
    let p = try halves(n)
    io.print("pair {p.lo} {p.hi}")
    return p.hi

function sum_to(n: int) -> int raises Odd
    require n >= 0 else Odd
    let total = 0
    let i = 0
    while i < n
        increase i by 1
        if i == 5
            require n < 5 else Odd
        increase total by i
    return total

function checked(n: int) -> int
    let s = try sum_to(n)
    else Odd
        return 0 - 1
    return s

main
    try report(12)
    else Odd
        io.print("no")
    try report(6)
    else Odd
        io.print("six is odd")
    try pair_show(8)
    else Odd
        io.print("no")
    try pair_show(3)
    else Odd
        io.print("pair odd")
    io.print("checked {checked(3)} {checked(6)} {checked(0 - 2)}")
