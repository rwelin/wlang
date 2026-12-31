// rules: code.ast.map code.ast.format code.ast.valid std.ast.categories code.ast.parse
// kind: run
// A statement with an else clause is an `or_else` node: its statement,
// names and body decode, format, rebuild and parse; a detail without an
// error name is invalid.
ast :: import "std/ast"
fmt :: import "std/fmt"

lines :: fn() -> code {
    b := ""
    stmts := #quote {
        x := f(a) else err, d { return _, err, .x(d) }
        x, y = g() else { return 1 }
        h(1) else e { return e }
        v := opt else { continue }
    }
    for i in 0..ast.count(stmts) {
        s := ast.at(stmts, i)
        line := ast.format(s)
        if n := ast.node(s).or_else {
            line = ast.join(line, " | ", ast.format(n.stmt))
            line = ast.join(line, " | ", ast.format(ast.make(ast.Node.or_else(n))))
            m := n
            m.detail = n.err
            m.err = ast.make(ast.Node.absent)
            v := "invalid"
            if ast.valid(ast.Node.or_else(m)) { v = "valid" }
            line = ast.join(line, " | ", v)
        }
        b = ast.join(b, line, "\n")
    }
    p := ast.parse_list("x := f() else e { return e }") else { return ast.value("parse failed") }
    b = ast.join(b, ast.format(p))
    return ast.value(b)
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", @lines())
    return 0
}
