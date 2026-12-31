# the byte arena of the text pool is full: 200 slices of 100 bytes are 20000 bytes, and the arena has
# 16384; the slice that does not fit stops the program with the line of the let (exit 60)
use io

main
    let long = "0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789"
    let i = 0
    while i < 200
        let u = strings.slice(long, 0, 100)
        increase i by 1
    io.print("done")
