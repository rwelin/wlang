// rules: code.ast.valid std.ast.categories code.ast.pure
// kind: run
// ast.valid checks categories, names and the restrictions of §3; std/ast
// functions are pure (they may be called in contracts).
ast :: import "std/ast"
fmt :: import "std/fmt"

nonempty :: fn(l: code) -> int
    requires ast.count(l) > 0
{
    return ast.count(l)
}

checks :: fn() -> code {
    stmt := ast.at(#quote { x := 1 }, 0)
    v1 := ast.valid(ast.Node.paren(ast.ident("x")))
    v2 := ast.valid(ast.Node.paren(stmt))                   // a statement as an operand
    v3 := ast.valid(ast.Node.ident("if"))                    // a keyword
    v4 := ast.valid(ast.Node.return_stmt(ast.list(ast.make(ast.Node.ident("_")), ast.ident("e"))))   // _ as an operand
    v5 := ast.valid(ast.Node.return_stmt(ast.list(ast.int_lit(1))))
    v6 := ast.valid(ast.Node.return_stmt(ast.int_lit(1)))   // not a list
    v7 := ast.valid(ast.Node.paren(ast.absent()))            // a required child
    v8 := ast.is_name("x1") && !ast.is_name("1x") && !ast.is_name("for") && !ast.is_name("")
    return ast.value(ast.join(v1, v2, v3, v4, v5, v6, v7, v8, " ", nonempty(ast.list(stmt))))
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", @checks())
    return 0
}
