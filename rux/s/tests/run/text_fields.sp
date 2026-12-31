# text in record fields: a construction, a copy, a text parameter of an action, a set of a text field
# in an action that changes the record and in a loop over a list of records, and text equality of fields
use io

type Person = record
    name: text
    city: text
    age: int

type Trip = record
    from: text
    to: text
    fare: money

action rename(p: Person, who: text) -> int
    changes p
    reject Blank if who == ""
    set p.name = who
    return 1

action route(t: Trip)
    reject Loop if t.from == t.to
    io.print("{t.from} -> {t.to}")

main
    let p = Person("Ann", "Oslo", 31)
    let copy = p
    io.print("{copy.name} from {copy.city}, {copy.age}")
    let r = try rename(p, "Bea")
    else Blank
        io.print("blank")
        return 1
    io.print("{p.name}")
    let trips = list of Trip
    add Trip("Oslo", "Rome", 12.50) to trips
    add Trip("Rome", "Rome", 1.00) to trips
    for each t in trips
        io.print("{t.from} {t.to} {t.fare}")
    let shown = Person("{p.name}!", "{p.city}", 1)
    io.print("{shown.name} {shown.city}")
    let first = Trip("Oslo", "Rome", 12.50)
    try route(first)
    let loop = Trip("Rome", "Rome", 1.00)
    try route(loop)
    io.print("unreached")
