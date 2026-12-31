# a map has room for 1024 keys: the 1025th new key stops the program with its line (exit 60)
use io

main
    let m = map of int to int
    let i = 0
    while i < 1025
        add i to m at i
        set i = i + 1
    io.print("never {count(m)}")
