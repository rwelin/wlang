bump :: fn(n: int) -> int {
    n += 1
    return n
}

main :: fn(sys: *System) -> int {
    return bump(1)
}
