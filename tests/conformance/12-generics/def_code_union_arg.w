// rules: generic.def.pending
// kind: run
// A union holding a local function of the check is pending.
U :: union { f: fn() -> int; n: int }
apply :: fn($u: U) -> int {
    K :: #run unwrap(u.f)()
    return K
}
g :: fn($T: type) -> int {
    inner :: fn() -> int { return size_of(T) }
    return apply(U.f(inner))
}
main :: fn(sys: *System) -> int { return g(u8) - 1 }
