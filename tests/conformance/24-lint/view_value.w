// rules: std.lint.view type.name.ct_value
// kind: compile-error
// flags: --lib
// lint.value gives the compile-time value the checker gave an expression,
// as a value node with its type and canonical text; a run-time expression
// and synthetic code have none.
lint :: import "std/lint"
ast  :: import "std/ast"
diag :: import "std/diag"

#lint values

Color :: enum { red; green }
RED :: Color.red

IsRed :: error "main.Color.red"
IsSeven :: error "7 of type int"
NoValue :: error "no value"

values :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if c := ast.node(x).const_decl {
            if ast.name(c.name) == "f" { walk(v, d, c.value) }
        }
    }
    if ast.present(lint.value(v, ast.int_lit(7))) { diag.report(d, IsSeven, lint.loc(v, ast.int_lit(7)), "synthetic") }
}

walk :: fn(v: *lint.View, d: *diag.Sink, c: code) {
    if k := ast.node(c).case_clause {
        for i in 0..ast.count(k.values) { report(v, d, ast.at(k.values, i)) }
    }
    if s := ast.node(c).define { report(v, d, ast.at(s.right, 0)) }
    kids := ast.children(c)
    for i in 0..ast.count(kids) { walk(v, d, ast.at(kids, i)) }
}

report :: fn(v: *lint.View, d: *diag.Sink, e: code) {
    x := ast.node(lint.value(v, e)).value else {
        diag.report(d, NoValue, lint.loc(v, e), "")
        return
    }
    if x.text == "main.Color.red" && x.type == Color { diag.report(d, IsRed, lint.loc(v, e), "") }
    if x.text == "7" && x.type == int { diag.report(d, IsSeven, lint.loc(v, e), "") }
}

f :: fn(c: Color, n: int) -> int {
    m := n
    k := 3 + 4
    switch c {
    case RED: return m
    case .green: return k
    }
}
