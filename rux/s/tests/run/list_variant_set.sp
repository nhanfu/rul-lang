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
    let q = Q(list of Command max 8, list of Job)
    try push(q, Done(7))
    add Job(Add("x"), 1) to q.history
    add Job(Quit, 2) to q.history
    set q.history[0].seq = 5
    for each j in q.history
        io.print("{describe(j.cmd)} {j.seq}")
        set j.cmd = Done(j.seq)
    io.print(describe(q.history[0].cmd))
    let copy = q
    let more = list of Command
    for each c in copy.jobs
        add c to more
    set q.jobs[0] = Quit
    set more[0] = Add("z")
    set q.history[1].cmd = Done(9)
    io.print("{describe(q.jobs[0])} {describe(more[0])} {describe(q.history[1].cmd)}")
    for each j in q.history
        set j = Job(Add("w"), 40 + j.seq)
    io.print("{describe(q.history[1].cmd)} {q.history[1].seq}")
    set q.history[0] = Job(Show, 1)
    io.print("{describe(q.history[0].cmd)} {q.history[0].seq}")
