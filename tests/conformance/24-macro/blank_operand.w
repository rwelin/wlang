// rules: code.ast.valid fn.placeholder.where
// kind: run
// `_` is a valid operand in code (code.ast.valid): a macro may write the
// return placeholder `return _, err`; checking the expansion decides
// whether `_` may stand there.
ast :: import "std/ast"
fmt :: import "std/fmt"

Odd :: error "odd"

guard :: fn(x: code) -> code {
    return #quote { if $(x) % 2 == 1 { return _, Odd } }
}

half :: fn(x: int) -> (int, Error) {
    @guard(x)
    return x / 2, ok
}

main :: fn(sys: *System) -> int {
    a, e1 := half(4)
    _, e2 := half(3)
    _ = fmt.print(sys.stdout, "% % %\n", a, e1 == ok, e2 == Odd)
    return 0
}
