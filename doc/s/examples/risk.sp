use io

type User = record
    name: text max 100
    orders: int

extern function hypot(x: float, y: float) -> float
    from c "libm.so.6"

extern function risk_score(user: User) -> float
    from process "python3 risk.py"
    reject Unavailable
    timeout 2 seconds
    ensure result >= 0 and result <= 1

main
    let user = User("An", 3)
    try risk_score(user)
        io.print("checked")
    else Unavailable
        io.print("review by hand")
