// rules: macro.splice.nested limit.macro.nodes
// kind: compile-error
// A result with more than 2^20 nodes.
ast :: import "std/ast"
big :: fn() -> code {
    l := #quote { f(1, 2) }
    for i in 0..19 { l = ast.concat(l, l) }
    return l
}
f :: fn(a: int, b: int) {}
main :: fn(sys: *System) -> int {
    @big()
    return 0
}
