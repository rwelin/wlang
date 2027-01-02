// rules: generic.def.pending macro.call.meaning
// kind: run
// A local function of the check inside a macro argument is pending: the
// check does not expand the invocation.
ast :: import "std/ast"
Cfg :: struct { f: fn() -> int }
m :: fn(c: Cfg) -> code { return ast.int_lit(cast(u64, c.f())) }
g :: fn($T: type) -> int {
    inner :: fn() -> int { return size_of(T) }
    return @m(Cfg.{ f = inner })
}
main :: fn(sys: *System) -> int { return g(int) - 8 }
