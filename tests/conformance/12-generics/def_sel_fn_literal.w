// rules: generic.def.select
// kind: run
// The same in a function literal.
g :: fn($K: bool) -> int {
    if K {
        f := fn() -> int { a: [3]int; return a[5] }
        return f()
    }
    return 0
}
main :: fn(sys: *System) -> int { return g(false) }
