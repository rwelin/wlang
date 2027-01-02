// rules: ct.trap.dep stmt.eval.own
// kind: run
// The same in a while condition.
no :: fn() -> bool { return false }
f :: fn($T: type) -> int {
    n := 0
    while no() && 10 / (size_of(T) - 8) == 0 { n += 1 }
    return n + 2
}
main :: fn(sys: *System) -> int { return f(int) }
