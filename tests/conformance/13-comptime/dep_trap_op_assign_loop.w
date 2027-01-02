// rules: ct.trap.dep ct.trap.stmt ct.must.exec
// kind: run
// The same in a loop body that does not run.
f :: fn($T: type, n: int) -> int {
    s := 0
    for j in 0..n {
        s += field_info(T, 0).offset
    }
    return s
}
main :: fn(sys: *System) -> int { return f(int, 0) }
