// rules: code.ast.map code.ast.format code.ast.valid std.ast.categories code.ast.parse code.ast.normative
// kind: run
// `else return [.v]` is an `or_else` node with ret: its statement and
// variant decode, format, rebuild and parse; with ret a body or an error
// name is invalid, and without ret a variant is; ast.VERSION is 4.
ast :: import "std/ast"
fmt :: import "std/fmt"

lines :: fn() -> code {
    b := ""
    stmts := #quote {
        x := f(a) else return
        x, y = g() else return .step
        h(1) else return .no_memory
    }
    for i in 0..ast.count(stmts) {
        s := ast.at(stmts, i)
        line := ast.format(s)
        if n := ast.node(s).or_else {
            line = ast.join(line, " | ", ast.format(n.stmt))
            line = ast.join(line, " | ", ast.format(n.variant))
            line = ast.join(line, " | ", ast.format(ast.make(ast.Node.or_else(n))))
            m := n
            m.err = #quote(e)
            with_err := "invalid"
            if ast.valid(ast.Node.or_else(m)) { with_err = "valid" }
            m = n
            m.ret = false
            no_ret := "invalid"
            if ast.valid(ast.Node.or_else(m)) { no_ret = "valid" }
            m.body = #quote { return 1 }
            m.variant = ast.make(ast.Node.absent)
            block := "invalid"
            if ast.valid(ast.Node.or_else(m)) { block = "valid" }
            line = ast.join(line, " | ", with_err, " ", no_ret, " ", block)
        }
        b = ast.join(b, line, "\n")
    }
    p := ast.parse_list("x := f() else return .v") else { return ast.value("parse failed") }
    b = ast.join(b, ast.format(p))
    return ast.value(ast.join(b, " ", ast.VERSION))
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", @lines())
    return 0
}
