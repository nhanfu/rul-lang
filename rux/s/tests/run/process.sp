use io

type User = record
    name: text max 100
    orders: int

type Tags = record
    who: User
    paid: money
    ok: bool

extern function risk_score(user: User) -> float
    from process "python3 rux/s/tests/run/echo.py"
    reject Blocked
    timeout 2 seconds
    ensure result >= 0 and result <= 1

extern function echo_text(t: text) -> text
    from process "python3 rux/s/tests/run/echo.py"

extern function twice(n: int, m: money, flag: bool, t: Tags) -> int
    from process "python3 rux/s/tests/run/echo.py"
    ensure result >= n

extern function slow(n: int) -> int
    from process "sleep 5"
    timeout 1 seconds

extern function gone(n: int) -> int
    from process "exit 7"

extern function hypot(x: float, y: float) -> float
    from c "libm.so.6"

function show(u: User) -> int
    try risk_score(u)
        io.print("{u.orders}: ok")
    else Blocked
        io.print("{u.orders}: blocked")
    else Unavailable
        io.print("{u.orders}: unavailable")
    return 0

main
    let a = show(User("An \"q\" é", 3))
    let b = show(User("b", 0))
    let c = show(User("c", 0 - 2))
    let d = show(User("d", 100))
    let e = show(User("garbage", 7))
    let t = try echo_text("line1 \\ \"x\" {a}")
    else
        return 2
    io.print(t)
    let v = try twice(4, 2.50, 1 == 1, Tags(User("z", 9), 1.05, 1 == 2))
    else Unavailable
        io.print("no")
        return 1
    io.print("{v}")
    try slow(1)
    else Timeout
        io.print("timeout")
    try gone(1)
    else Unavailable
        io.print("gone")
    let w = try twice(9999999, 0.00, 1 == 2, Tags(User("", 0), 0.00, 1 == 2))
    else
        io.print("ensure failed")
        return 3
