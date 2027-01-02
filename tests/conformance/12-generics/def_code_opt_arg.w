// rules: generic.def.pending
// kind: run
// An optional holding a local function of the check is pending.
apply :: fn($f: ?fn() -> int) -> int {
    K :: #run unwrap(f)()
    return K
}
g :: fn($T: type) -> int {
    inner :: fn() -> int { return size_of(T) }
    o: ?fn() -> int = inner
    return apply(inner)
}
main :: fn(sys: *System) -> int { return g(u8) - 1 }
