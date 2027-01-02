// rules: generic.def.pending
// kind: run
// The same, with g not instantiated: the check makes no instantiation of
// apply.
Cfg :: struct { f: fn() -> int }
apply :: fn($c: Cfg) -> int {
    K :: #run c.f()
    a: [K]u8
    return len(a)
}
g :: fn($T: type) -> int {
    inner :: fn() -> int { x: [size_of(T)]u8; return len(x) }
    return apply(Cfg.{ f = inner })
}
main :: fn(sys: *System) -> int { return 0 }
