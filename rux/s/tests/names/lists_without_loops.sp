# [e for x in xs where c], first x in xs where c, range, dedup, and "statement for x in xs where c"
type Item = record
    id: int
    ok: bool

type Box = record
    items: list of Item
    seen: list of int

function ids(items: list of Item) -> list of int
    return dedup([x.id for x in items where x.ok])

function pairs(a: list of int, b: list of int) -> list of int
    return [x * 10 + y for x in a for y in b where y > x] & a

function lookup(items: list of Item, id: int) -> Item?
    return first x in items where x.id == id

function doubled(xs: list of int) -> list of int
    return [xs[i] * 2 for i in range(count(xs))]

action mark(box: Box, id: int)
    changes box.seen
    reject Twice if id in box.seen
    add id to box.seen

action mark_all(box: Box)
    changes box.seen
    try mark(box, x.id) for x in box.items where x.ok
    add x.id to box.seen for x in box.items
    remove n from box.seen for n in ids(box.items)

action marked_once(box: Box)
    changes box.seen
    try mark_all(box)
    else Twice
        add 0 to box.seen
