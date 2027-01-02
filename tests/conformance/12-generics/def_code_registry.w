// rules: generic.def.pending ct.registry.def
// kind: run
// A local function of the check passed in an aggregate is pending, so no
// instantiation runs it: it registers no key (g is not instantiated).
fmt :: import "std/fmt"
R :: struct {}
Cfg :: struct { f: fn() -> string }
apply :: fn($c: Cfg) -> StaticId {
    K :: #run c.f()
    return static_id(R, K)
}
g :: fn($T: type) -> StaticId {
    inner :: fn() -> string { return "leaked" }
    return apply(Cfg.{ f = inner })
}
main :: fn(sys: *System) -> int {
    for i in 0..static_count(R) { _ = fmt.print(sys.stdout, "%\n", static_key(static_at(R, i))) }
    return 0
}
