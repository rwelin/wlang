// rules: generic.def.pending generic.typefn.created
// kind: run
// A local function of the check inside a type-function argument is
// pending: the check does not instantiate Box with it.
Cfg :: struct { f: fn() -> int }
Box :: fn($c: Cfg) -> type { return struct { a: [c.f()]u8 } }
g :: fn($T: type) -> int {
    inner :: fn() -> int { return size_of(T) }
    b: Box(Cfg.{ f = inner })
    return len(b.a)
}
main :: fn(sys: *System) -> int { return g(int) - 8 }
