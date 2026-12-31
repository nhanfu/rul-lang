# a text with a part made in a loop: each pass takes a text handle, and the 1025th stops the program
# with the line of the literal (exit 60)
use io

main
    let i = 0
    while i < 2000
        let t = "x{i}"
        increase i by 1
    io.print("done")
