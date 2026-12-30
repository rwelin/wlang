// rules: code.ast.source code.value.kinds code.ast.positions
// kind: run
// ast.source is the exact program text of a view (macro arguments keep
// their spacing and comments); synthetic codes have none; ast.text falls
// back to the canonical text.
ast :: import "std/ast"
fmt :: import "std/fmt"

show :: fn(c: code) -> code {
    src := "none"
    if s := ast.source(c) { src = s }
    q := #quote(1)
    synthetic := ast.source(q) == none && ast.source(ast.ident("v")) == none
    parsed, _ := ast.parse_expr("a  +  b")
    return ast.value(ast.join("[", src, "] [", ast.text(ast.make(ast.node(c))), "] ", synthetic, " ", ast.source(parsed) == none))
}

main :: fn(sys: *System) -> int {
    a := 1
    b := 2
    _ = fmt.print(sys.stdout, "%\n", @show(f( a,   // first
        b )  ))
    _ = fmt.print(sys.stdout, "%\n", @show(a+b))
    return 0
}
