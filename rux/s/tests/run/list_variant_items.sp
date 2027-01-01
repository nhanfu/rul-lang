use io
use strings

type Command = Add(title: text) | Done(id: int) | Show | Quit

type Job = record
    cmd: Command
    seq: int

type Q = record
    jobs: list of Command max 8
    history: list of Job

action push(q: Q, c: Command)
    changes q.jobs
    add c to q.jobs

function describe(c: Command) -> text
    match c
        case Add(title)
            return "add {title}"
        case Done(id)
            return "done {id}"
        case Show
            return "show"
        case Quit
            return "quit"
    return "?"

main
    let cs = [Add("a"), Done(2), Show]
    for each c in cs
        io.print(describe(c))
    let q = Q(list of Command max 8, list of Job)
    try push(q, Done(7))
    try push(q, Add("milk"))
    let first = q.jobs[0]
    io.print(describe(first))
    io.print(describe(q.jobs[1]))
    add Job(Add("x"), 1) to q.history
    add Job(Quit, 2) to q.history
    for each j in q.history
        match j.cmd
            case Add(title)
                io.print("job add {title} {j.seq}")
            case Quit
                io.print("job quit {j.seq}")
            case Done(id)
                io.print("job done {id}")
            case Show
                io.print("job show")
    let c = q.history[0].cmd
    io.print(describe(c))
    io.print(describe(q.history[1].cmd))
