type Box = record
    seen: list of int
    other: list of int

action f(box: Box, xs: list of int)
    changes box.seen
    add x to xs for x in [1, 2] where x > 0
