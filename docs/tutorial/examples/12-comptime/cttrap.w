table :: fn(n: int) -> [8]int {
    t : [8]int
    for i in 0..n {
        t[i] = i * i
    }
    return t
}

SQUARES :: table(10)

main :: fn(sys: *System) -> int {
    return SQUARES[3]
}
