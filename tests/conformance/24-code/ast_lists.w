// rules: code.ast.normative code.value.immutable std.src.supplied
// kind: run
// List operations (a list item stands for its items), children, equal
// (names, not contexts or positions).
ast :: import "std/ast"
fmt :: import "std/fmt"

lists :: fn(arg: code) -> code {
    l := ast.list(#quote(a), #quote(b))
    m := ast.concat(l, #quote(c))
    n := ast.concat(#quote(z), m)
    p := ast.push(n, #quote(q))
    kids := ast.children(#quote(f(x, y + 1)))
    e1 := ast.equal(#quote(a + 1), ast.make(ast.Node.binary(ast.Binary.{ op = .add, left = ast.ident("a"), right = ast.int_lit(1) })))
    e2 := ast.equal(#quote(a + 1), #quote(a + 2))
    e3 := ast.equal(arg, #quote(u * v))         // a view and a synthetic node
    e4 := ast.equal(ast.fresh("t"), ast.fresh("t")) && ast.equal(ast.ident("t"), #quote(t))
    return ast.value(ast.join(ast.format(m), " | ", ast.format(n), " | ", ast.count(p), " | ",
        ast.count(kids), " ", ast.format(ast.at(kids, 2)), " | ", e1, e2, e3, e4))
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", @lists(u*v))
    return 0
}
