# a text value made in a loop: the text pool holds 1024 texts, the 1025th stops the program with the
# line of the literal (exit 60); the literal is at line 8
use io

main
    let i = 0
    while i < 2000
        let t = "x"
        increase i by 1
    io.print("done")
