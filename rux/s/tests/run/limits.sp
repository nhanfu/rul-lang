# limits: a max given apart from its field: a full list and a long text are Full in an action
use io

type Job = record
    payload: text
    tries: int

type Queue = record
    jobs: list of Job
    name: text

action push(q: Queue, p: text)
    changes q.jobs
    add Job(p, 0) to q.jobs

limits
    Queue.jobs max 2
    Job.payload max 5
    Queue.name max 1_000 bytes

main
    let q = Queue([], "main")
    try push(q, "one")
    try push(q, "toolong")
    else Full
        io.print("too long")
    try push(q, "two")
    try push(q, "six")
    else Full
        io.print("queue full")
    io.print("{count(q.jobs)} {q.name}")
