# a map as a record field: built empty or from a map, read, written, looped over, copied with the record
use io
use strings

type Book = record
    title: text
    copies: int

type Library = record
    stock: map of text to int
    books: map of int to Book
    n: int

action restock(lib: Library, name: text)
    changes lib.stock
    reject Missing if not (name in lib.stock)
    increase lib.stock[name] by 10

action renamed(lib: Library, name: text) -> Library
    changes lib.n
    reject Missing if not (name in lib.stock)
    set lib.n = 9
    return lib

function total(lib: Library) -> int
    return sum v for v in values(lib.stock)

main
    let lib = Library(map of text to int, map of int to Book, 0)
    add 3 to lib.stock at "a"
    add 4 to lib.stock at "b"
    add Book("Dune", 2) to lib.books at 1
    io.print("{lib.stock["a"]} {count(lib.stock)} {"b" in lib.stock} {lib.books[1].title}")
    try restock(lib, "a")
    try restock(lib, "zz")
    else Missing
        io.print("missing")
    for each k in keys(lib.stock)
        io.print("{k} {lib.stock[k]}")
    for each b in values(lib.books)
        set b.copies = 5
    set lib.books[1].title = "Emma"
    io.print("{total(lib)} {lib.books[1].copies} {lib.books[1].title}")
    let other = lib
    set other.stock["a"] = 0
    remove "b" from other.stock
    io.print("{lib.stock["a"]} {count(lib.stock)} {count(other.stock)}")
    let m = map of text to int
    add 7 to m at "x"
    let lib2 = Library(m, map of int to Book, 1)
    add 8 to m at "y"
    io.print("{count(lib2.stock)} {count(m)} {lib2.stock["x"]}")
    let second = try renamed(lib, "a")
    else Missing
        return 1
    io.print("{second.n} {count(second.stock)} {second.stock["a"]}")
    let first = try renamed(lib, "c")
    else Missing
        io.print("no c")
        return 2
    io.print("{first.n}")
