use io
use strings

type Book = record
    title: text max 200
    author: text
    copies: int check value >= 0 and value <= 1_000

type Command = Borrow(title: text) | Return(title: text) | List | Quit

action borrow(shelf: map of text to Book, title: text)
    changes shelf
    reject Unknown  if not (title in shelf)
    reject NoneLeft if shelf[title].copies == 0
    decrease shelf[title].copies by 1

action give_back(shelf: map of text to Book, title: text)
    changes shelf
    reject Unknown if not (title in shelf)
    increase shelf[title].copies by 1

function parse(line: text) -> Command?
    let words = strings.split(line, " ")
    require count(words) > 0 else none
    let rest = strings.join(words.from(1), " ")
    if words[0] == "borrow"
        return Borrow(rest)
    if words[0] == "return"
        return Return(rest)
    if words[0] == "list"
        return List
    if words[0] == "quit"
        return Quit
    return none

function suggest(shelf: map of text to Book, typed: text) -> text
    return ai "the title on the shelf the user most likely meant" using typed, keys(shelf)

main
    let shelf = map of text to Book
    add Book("Dune", "Herbert", 2) to shelf at "Dune"
    while true
        let command = parse(io.read_line()) else
            io.print("unknown command")
            skip
        match command
            case Quit
                stop
            case List
                for each book in values(shelf) where book.copies > 0
                    io.print("{book.title} x{book.copies}")
            case Borrow(title)
                try borrow(shelf, title)
                else Unknown
                    io.print("did you mean {suggest(shelf, title)}?")
                else NoneLeft
                    io.print("all borrowed")
            case Return(title)
                try give_back(shelf, title)
                else io.print("not ours")

limits
    default text max 1_000 bytes
