# int(t) is optional: without else it is refused with its line (its else block is what reads it)
use io

main
    let t = io.read_all()
    let n = int(t)
    io.print("{n}")
