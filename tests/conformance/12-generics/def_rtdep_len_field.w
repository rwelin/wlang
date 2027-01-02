// rules: generic.def.rtdep
// kind: run
// len of an array field of a run-time parameter is comptime-known.
S :: struct { a: [3]u8 }
g :: fn($T: type, s: S) -> int {
    K :: size_of(T) + len(s.a)
    return K
}
main :: fn(sys: *System) -> int { s: S; return g(int, s) - 11 }
