type Money2 = record
    price: money check value > 0
    qty: int
    invariant price > 0

function cost(q: int) -> money raises Empty
    require q > 0 else Empty
    return 2.50

action buy(q: int) -> money
    changes q
    ensure q < 10 else TooMany
    return 2.50
