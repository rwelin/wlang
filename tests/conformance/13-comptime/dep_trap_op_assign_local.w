// rules: ct.trap.dep ct.trap.stmt stmt.assign.order
// kind: run
// A compound assignment to a plain local whose value traps, under a
// run-time condition (it crashed the lowerer).
f :: fn($T: type, n: int) -> int {
    s := 0
    if n > 0 { s += field_info(T, 0).offset }
    return s
}
main :: fn(sys: *System) -> int { return f(int, 0) }
