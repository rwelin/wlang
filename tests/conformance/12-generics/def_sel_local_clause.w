// rules: generic.def.select
// kind: run
// A violated clause in a local function under a pending selection.
size_at :: fn($N: int) -> int requires N > 1 { return N }
g :: fn($K: bool) -> int {
    if K {
        inner :: fn() -> int { return size_at(1) }
        return inner()
    }
    return 0
}
main :: fn(sys: *System) -> int { return g(false) }
