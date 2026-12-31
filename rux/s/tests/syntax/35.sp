extern function risk(x: int) -> int
    from c "x.so"
    retry 3
