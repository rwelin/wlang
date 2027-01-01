main :: fn(sys: *System) -> int {
    total := 0
    for i in 0..3 {
        total := total + i      // a second 'total' in an inner block
    }
    return total
}
