use io

extern function run_job(payload: text) -> bool
    from rux "worker.run_job"

type JobState = Queued | Running | Done | Failed

type Job = record
    id: int
    payload: text max 1_000
    attempts: int check value >= 0
    state: JobState

type Queue = record
    jobs: list of Job
    next_id: int check value >= 1

limits
    Queue.jobs max 100

action enqueue(q: Queue, payload: text)
    changes q.jobs, q.next_id
    reject Empty if payload == ""
    add Job(q.next_id, payload, 0, Queued) to q.jobs
    increase q.next_id by 1

function next_queued(q: Queue) -> Job?
    tune "keep a pointer to the first queued job instead of scanning from the start"
    for each j in q.jobs
        if j.state == Queued
            return j
    return none

action start(q: Queue, id: int)
    changes q.jobs
    reject NoSuchJob if not any j in q.jobs: j.id == id
    reject NotQueued if any j in q.jobs: j.id == id and j.state != Queued
    for each j in q.jobs where j.id == id
        set j.state = Running
        increase j.attempts by 1

action finish(q: Queue, id: int, ok: bool)
    changes q.jobs
    reject NoSuchJob if not any j in q.jobs: j.id == id
    reject NotRunning if any j in q.jobs: j.id == id and j.state != Running
    for each j in q.jobs where j.id == id
        if ok
            set j.state = Done
        else if j.attempts < 3
            set j.state = Queued
        else
            set j.state = Failed

main
    let q = Queue([], 1)
    try enqueue(q, "resize img-1")
    else Full
        io.print("queue full")
    try enqueue(q, "")
    else Empty
        io.print("empty payload")
    while true
        let job = next_queued(q) else stop
        try start(q, job.id)
        else NotQueued
            skip
        let ok = run_job(job.payload)
        try finish(q, job.id, ok)
        else NoSuchJob
            io.print("job {job.id} vanished")
