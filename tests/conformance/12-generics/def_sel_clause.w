// rules: generic.def.select fn.requires.ct_params
// kind: run
// A violated clause under a pending selection is not reported by the
// check: g(false) does not select it.
size_at :: fn($N: int) -> int requires N > 1 { return N }
g :: fn($K: bool) -> int {
    if K { return size_at(1) }
    return 0
}
main :: fn(sys: *System) -> int { return g(false) }
