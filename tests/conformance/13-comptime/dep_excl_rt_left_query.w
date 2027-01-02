// rules: ct.trap.dep stmt.eval.own
// kind: run
// A run-time left operand (a call with no run-time local) keeps && short-
// circuiting when its right operand has a dependent trapping query.
no :: fn() -> bool { return false }
f :: fn($T: type) -> int {
    if no() && field_info(T, 0).offset == 0 { return 1 }
    return 2
}
main :: fn(sys: *System) -> int { return f(int) }
