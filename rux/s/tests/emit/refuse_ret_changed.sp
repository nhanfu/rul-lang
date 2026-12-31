# a changed parameter named ret clashes with the value field of Out_f: refused with its line
type Acc = record
    ret: int

action f(ret: Acc) -> int
    changes ret
    decrease ret.ret by 1
    return 1

main
    io.print("x")
