// rules: generic.def.pending ct.registry.def
// kind: run
// The same, with a local function that instantiates another generic.
fmt :: import "std/fmt"
R :: struct {}
Cfg :: struct { f: fn() -> string }
apply :: fn($c: Cfg) -> StaticId {
    K :: #run c.f()
    return static_id(R, K)
}
twice :: fn(x: $U) -> U { return x + x }
g :: fn($T: type) -> StaticId {
    inner :: fn() -> string {
        n := twice(3)
        if n == 6 { return "six" }
        return "other"
    }
    return apply(Cfg.{ f = inner })
}
main :: fn(sys: *System) -> int {
    for i in 0..static_count(R) { _ = fmt.print(sys.stdout, "%\n", static_key(static_at(R, i))) }
    return 0
}
