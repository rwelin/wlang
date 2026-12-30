// rules: code.ast.roundtrip code.ast.map code.ast.normative
// kind: run
// node and make are inverse: ast.node(ast.make(n)) equals n, for nodes
// decoded from quotes and for nodes built directly; ast.VERSION.
ast :: import "std/ast"
fmt :: import "std/fmt"

same :: fn(a: ast.Node, b: ast.Node) -> bool {
    return ast.equal(ast.make(a), ast.make(b))
}

again :: fn(c: code) -> bool {
    n := ast.node(c)
    return same(ast.node(ast.make(n)), n) && ast.equal(ast.make(n), c)
}

decode :: fn() -> code {
    e := #quote(f(x, 2) + -y)
    n := ast.node(e)
    b := n.binary
    l := ast.node(unwrap(b).left).call
    out := ast.join(unwrap(b).op == .add, " ", ast.format(unwrap(l).callee), " ", ast.count(unwrap(l).args), " ")
    u := ast.node(unwrap(b).right).unary
    out = ast.join(out, unwrap(u).op == .neg, " ", ast.name(unwrap(u).operand))
    p := ast.node(#quote((1)))
    if q := p.paren { out = ast.join(out, " paren ", unwrap(ast.node(q).int_lit)) }
    return ast.value(out)
}

build :: fn() -> code {
    sum := ast.make(ast.Node.binary(ast.Binary.{ op = .mul, left = ast.ident("a"), right = ast.int_lit(4) }))
    call := ast.make(ast.Node.call(ast.Call.{ callee = ast.ident("g"), args = ast.list(sum, ast.string_lit("s")) }))
    return ast.value(ast.join(ast.format(call), " ", again(call), " ", again(#quote(xs[1..n].y.*)),
        " ", again(ast.at(#quote { if a := f() { g(a) } else { h() } }, 0)), " ", ast.VERSION))
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n%\n", @decode(), @build())
    return 0
}
