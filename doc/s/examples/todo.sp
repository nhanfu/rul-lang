use io
use strings

type Task = record
    id: int
    title: text max 200
    done: bool

type Command = Add(title: text) | Done(id: int) | Show | Quit

function parse(line: text) -> Command?
    let words = strings.split(line, " ")
    require count(words) > 0 else none
    if words[0] == "add"
        return Add(strings.join(words.from(1), " "))
    if words[0] == "done" and count(words) == 2
        let id = int(words[1]) else return none
        return Done(id)
    if words[0] == "show"
        return Show
    if words[0] == "quit"
        return Quit
    return none

function open_count(tasks: list of Task) -> int
    tune "show runs after every command, keep it cheap for thousands of tasks"
    let n = 0
    for each t in tasks where not t.done
        increase n by 1
    return n

action add_task(tasks: list of Task, title: text)
    changes tasks
    reject Empty if title == ""
    add Task(count(tasks) + 1, title, false) to tasks

action finish(tasks: list of Task, id: int)
    changes tasks
    reject NoSuchTask if not any t in tasks: t.id == id
    reject AlreadyDone if any t in tasks: t.id == id and t.done
    for each t in tasks where t.id == id
        set t.done = true

main
    let tasks = []
    while true
        let line = io.read_line() else stop
        let command = parse(line) else
            io.print("unknown command")
            skip
        match command
            case Add(title)
                try add_task(tasks, title)
                else Empty
                    io.print("title needed")
            case Done(id)
                try finish(tasks, id)
                else NoSuchTask
                    io.print("no task {id}")
                else AlreadyDone
                    io.print("already done")
            case Show
                for each t in tasks
                    let mark = " "
                    if t.done
                        set mark = "x"
                    io.print("[{mark}] {t.id} {t.title}")
                io.print("{open_count(tasks)} open")
            case Quit
                stop
