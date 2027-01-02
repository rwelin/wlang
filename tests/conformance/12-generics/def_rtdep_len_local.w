// rules: generic.def.rtdep
// kind: run
// len of a local array is comptime-known: a pending constant that uses it
// has no run-time dependence.
g :: fn($T: type) -> int {
    arr: [4]u8
    K :: size_of(T) + len(arr)
    return K
}
main :: fn(sys: *System) -> int { return g(int) - 12 }
