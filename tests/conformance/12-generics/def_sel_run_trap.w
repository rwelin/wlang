// rules: generic.def.select
// kind: run
// A trapping #run under a pending selection is not reported by the check.
div :: fn(a: int, b: int) -> int { return a / b }
g :: fn($K: bool) -> int {
    if K {
        X :: #run div(1, 0)
        return X
    }
    return 0
}
main :: fn(sys: *System) -> int { return g(false) }
