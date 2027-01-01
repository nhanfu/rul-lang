# + - * and increase at the ends of int, where the result still fits; the least int prints whole
use io

main
    let top = 9223372036854775807
    let low = 0 - top - 1
    io.print("{top - 1 + 1} {low + 1 - 1} {top - top} {low / 2} {low % (0 - 1)} {top * 1} {low * 1}")
    io.print("{3037000499 * 3037000499} {(0 - 2) * 4611686018427387904} {0 * low}")
    let n = top - 1
    increase n by 1
    io.print("{n}")
    let t = "{low} {low + 1}"
    io.print(t)
    let c = 0.00 - 92233720368547758.07 - 0.01
    io.print("{c}")
    io.print("{"{c}"}")
