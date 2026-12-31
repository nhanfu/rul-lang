extern function risk(x: int) -> int
    from process "python3 risk.py"
    reject Unavailable
    timeout 2 seconds
    ensure result >= 0

extern function hypot(x: float, y: float) -> float
    from c "libm.so.6"
