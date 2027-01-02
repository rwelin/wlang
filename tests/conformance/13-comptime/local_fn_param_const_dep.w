// rules: ct.dep.param ct.trap.dep
// kind: run
// The same through a local constant.
f :: fn($T: type, d: bool) -> int {
    K :: size_of(T)
    g :: fn(x: [K]int) -> int { return x[9] }
    if d { a: [K]int; return g(a) }
    return 0
}
main :: fn(sys: *System) -> int { k := 1; return f(int, k > 5) }
