// rules: code.ast.parse
// kind: run
// parse_expr and parse_list: results, and SyntaxError with the byte offset.
ast :: import "std/ast"
fmt :: import "std/fmt"

expr :: fn(s: string) -> code {
    c, err, d := ast.parse_expr(s)
    if err != ok {
        return ast.value(ast.join(error_name(err), " at ", d.offset))
    }
    return ast.value(ast.format(c))
}

list :: fn(s: string) -> code {
    c, err, d := ast.parse_list(s)
    if err != ok {
        return ast.value(ast.join(error_name(err), " at ", d.offset))
    }
    return ast.value(ast.join(ast.count(c), ": ", ast.format(c)))
}


main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n%\n%\n", @expr("  f( a ,b)  +1"), @expr("a + "), @expr("a b"))
    _ = fmt.print(sys.stdout, "%\n%\n%\n", @list("x := 1\ny := x"), @list("x := (1"), @expr(""))
    return 0
}
