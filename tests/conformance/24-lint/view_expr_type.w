// rules: std.lint.view std.lint.loc lint.report
// kind: compile-error
// flags: --lib
// lint.expr_type gives the checked type of an expression of program text;
// there is none for synthetic code and in a generic body. Code without a
// position is located at the #lint operand.
lint :: import "std/lint"
ast  :: import "std/ast"
diag :: import "std/diag"

#lint types

IsInt :: error "int"
IsString :: error "string"
NotTyped :: error "no type"

types :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if c := ast.node(x).const_decl {
            if ast.name(c.name) == "f" || ast.name(c.name) == "g" { walk(v, d, c.value) }
        }
    }
    _, known := lint.expr_type(v, ast.int_lit(1))
    if !known { diag.report(d, NotTyped, lint.loc(v, ast.int_lit(1)), "synthetic") }
}

walk :: fn(v: *lint.View, d: *diag.Sink, c: code) {
    t, known := lint.expr_type(v, c)
    if known && t == int { diag.report(d, IsInt, lint.loc(v, c), "int") }
    if known && t == string { diag.report(d, IsString, lint.loc(v, c), "string") }
    kids := ast.children(c)
    for i in 0..ast.count(kids) { walk(v, d, ast.at(kids, i)) }
}

f :: fn(s: string) -> int {
    return len(s) * 2
}

g :: fn(s: string, x: $T) -> int {
    return len(s) * 2
}
