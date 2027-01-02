// rules: code.ast.map code.ast.format code.ast.valid code.ast.parse code.ast.normative decl.tag.form
// kind: run
// The tags of a case clause are Case.tags: they decode, format, rebuild
// and parse; a tag list of anything but expressions is invalid.
ast :: import "std/ast"
fmt :: import "std/fmt"

lines :: fn() -> code {
    b := ""
    sw := ast.at(#quote {
        switch x {
        case 1: f()
        #tag mark
        #tag lint.intended_else
        else: g()
        }
    }, 0)
    s := ast.node(sw).switch_stmt else { return ast.value("not a switch") }
    for i in 0..ast.count(s.cases) {
        cl := ast.at(s.cases, i)
        k := ast.node(cl).case_clause else { return ast.value("not a clause") }
        line := ast.join(ast.format(cl), " | ", ast.count(k.tags))
        line = ast.join(line, " | ", ast.format(ast.make(ast.Node.case_clause(k))))
        m := k
        m.tags = #quote { f() }
        bad := "invalid"
        if ast.valid(ast.Node.case_clause(m)) { bad = "valid" }
        line = ast.join(line, " | ", bad)
        b = ast.join(b, line, "\n")
    }
    p := ast.parse_list("switch y { #tag t; case 2: }") else { return ast.value("parse failed") }
    b = ast.join(b, ast.format(p))
    return ast.value(ast.join(b, " ", ast.VERSION))
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "%\n", @lines())
    return 0
}
