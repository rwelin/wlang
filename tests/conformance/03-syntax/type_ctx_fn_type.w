// rules: syn.type_ctx.flag syn.type_ctx.where syn.type_ctx.reset
// kind: run
// in "make :: fn() -> fn(x: int) -> int { ... }" the "{" belongs to make:
// a function type in type context never takes a body
fmt :: import "std/fmt"
inc :: fn(x: int) -> int { return x + 1 }
make :: fn() -> fn(x: int) -> int {
    return inc
}
Ops :: struct { f: fn(x: int) -> int }
apply :: fn(f: fn(x: int) -> int, v: int) -> int { return f(v) }
main :: fn(sys: *System) -> int {
    g : fn(x: int) -> int = make()
    o := Ops.{ f = inc }
    // in call arguments the flag is reset: a literal with a body is allowed
    r := apply(fn(x: int) -> int { return x * 10 }, 4)
    _ = fmt.print(sys.stdout, "% % %\n", g(1), o.f(2), r)
    return 0
}
