// rules: macro.hyg.resolve macro.hyg.context
// kind: compile-error
// A fresh name resolves only to a binding with the same fresh context.
ast :: import "std/ast"
get :: fn() -> code { return #quote { $(ast.fresh("v")) := 1; use($(ast.fresh("v"))) } }
use :: fn(x: int) {}
main :: fn(sys: *System) -> int {
    @get()
    return 0
}
