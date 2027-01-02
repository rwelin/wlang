// rules: generic.def.pending
// kind: run
// A function literal of the check inside an aggregate $ argument is
// pending.
Cfg :: struct { f: fn() -> int }
apply :: fn($c: Cfg) -> int {
    K :: #run c.f()
    return K
}
g :: fn($T: type) -> int {
    return apply(Cfg.{ f = fn() -> int { return size_of(T) } })
}
main :: fn(sys: *System) -> int { return g(int) - 8 }
