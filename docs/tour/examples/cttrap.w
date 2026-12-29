first :: fn(xs: []int) -> int {
    return xs[0]
}

empty :: fn() -> int {
    xs : [0]int
    return first(xs[..])
}

N :: empty()

main :: fn(sys: *System) -> int { return N }
