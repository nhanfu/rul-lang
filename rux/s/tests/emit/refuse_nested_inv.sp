use io

type P = record
    s: int
    invariant s >= 0

type L = record
    p: P

main
    let two = list of L
