// rules: ct.dep.param ct.trap.dep
// kind: trap
// Reached, the literal's fold traps at run time.
f :: fn($T: type, d: bool) -> int {
    g := fn(x: [size_of(T)]int) -> int { return x[9] }
    if d { a: [size_of(T)]int; return g(a) }
    return 0
}
main :: fn(sys: *System) -> int { k := 1; return f(int, k > 0) }
