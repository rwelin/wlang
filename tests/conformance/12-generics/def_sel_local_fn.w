// rules: generic.def.select
// kind: run
// A trapping fold in a local function declared under a pending selection is not reported by the check.
g :: fn($K: bool) -> int {
    if K {
        inner :: fn() -> int { a: [3]int; return a[5] }
        return inner()
    }
    return 0
}
main :: fn(sys: *System) -> int { return g(false) }
