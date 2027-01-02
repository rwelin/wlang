// rules: ct.dep.param ct.trap.dep
// kind: run
// A function literal's parameter whose type depends on T: its fold is
// dependent, and not reached.
f :: fn($T: type, d: bool) -> int {
    g := fn(x: [size_of(T)]int) -> int { return x[9] }
    if d { a: [size_of(T)]int; return g(a) }
    return 0
}
main :: fn(sys: *System) -> int { k := 1; return f(int, k > 5) + f([16]u8, k > 5) }
