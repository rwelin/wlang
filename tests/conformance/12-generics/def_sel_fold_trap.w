// rules: generic.def.select
// kind: run
// A trapping fold under a pending selection is not reported by the check.
g :: fn($N: int) -> int {
    a: [3]int
    if N > 5 { return a[5] }
    return 0
}
main :: fn(sys: *System) -> int { return g(1) }
