// rules: ct.trap.dep ct.trap.stmt
// kind: trap
// The same in a labelled loop that runs: it traps.
// labeled for loop with a trapping header, labeled continue around a trap statement
f :: fn($T: type, n: int) -> int {
    s := 0
    outer: for i in 0..n {
        for j in 0..n {
            if j == 1 { continue outer }
            s += field_info(T, 0).offset
        }
    }
    return s
}
main :: fn(sys: *System) -> int { return f(int, 2) }
