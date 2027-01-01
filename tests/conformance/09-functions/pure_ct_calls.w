// rules: fn.pure.transitive
// kind: run
// Calls in compile-time evaluations inside a body (a local constant, a
// #run operand, an #insert operand) are not calls of the function: an
// impure compile-time helper leaves it pure, usable in an assert.
ast :: import "std/ast"
twice :: fn(f: fn(x: int) -> int, x: int) -> int { return f(f(x)) }     // calls a function value: impure
inc :: fn(x: int) -> int { return x + 1 }
add_one :: fn(name: string) -> code {
    n := ast.ident(name)
    if twice(inc, 0) != 2 { return ast.list() }
    return #quote { $(n) += 1 }
}
k :: fn() -> int {
    N :: twice(inc, 1)
    r := N + #run twice(inc, 2)
    #insert add_one("r")
    return r
}
main :: fn(sys: *System) -> int {
    assert(k() == 8)
    return 0
}
