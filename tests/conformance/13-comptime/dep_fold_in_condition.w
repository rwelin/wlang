// rules: ct.trap.dep ct.trap.stmt stmt.reach.static
// kind: run
// An unfolded fold in an if condition makes the if a trap statement.
f :: fn($N: int, deep: bool) -> int {
    if deep {
        if 10 / N > 0 {
            a: [N - 1]int
            return len(a)
        }
    }
    return 0
}
main :: fn(sys: *System) -> int { return f(0, false) }
