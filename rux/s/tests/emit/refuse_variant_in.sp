use io

type C = A(x: int) | B

main
    let cs = list of C
    add A(1) to cs
    if B in cs
        io.print("b")
