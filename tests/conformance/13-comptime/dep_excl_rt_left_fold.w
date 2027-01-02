// rules: ct.trap.dep stmt.eval.own
// kind: run
// The same with an unfolded fold in the right operand.
no :: fn() -> bool { return false }
f :: fn($T: type) -> int {
    if no() && 10 / (size_of(T) - 8) == 0 { return 1 }
    return 2
}
main :: fn(sys: *System) -> int { return f(int) }
