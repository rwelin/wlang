// rules: generic.def.pending
// kind: run
// A local function of the check inside a folded struct is pending: the
// check does not instantiate apply with it (its code never runs); g(int)
// does, with its own inner.
Cfg :: struct { f: fn() -> int }
apply :: fn($c: Cfg) -> int {
    K :: #run c.f()
    return K
}
g :: fn($T: type) -> int {
    inner :: fn() -> int { return size_of(T) }
    return apply(Cfg.{ f = inner })
}
main :: fn(sys: *System) -> int { return g(int) - 8 }
