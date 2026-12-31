// rules: std.lint.view
// kind: compile-error
// flags: --lib
// lint.denoted gives the type a type expression denotes.
lint :: import "std/lint"
ast  :: import "std/ast"
diag :: import "std/diag"

#lint types

Bytes :: error "[]u8"
PtrBytes :: error "*[]u8"
OptInt :: error "?int"

types :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if c := ast.node(x).const_decl {
            if ast.name(c.name) == "h" { walk(v, d, c.value) }
        }
    }
}

walk :: fn(v: *lint.View, d: *diag.Sink, c: code) {
    t, known := lint.denoted(v, c)
    if known && t == []u8 { diag.report(d, Bytes, lint.loc(v, c), "") }
    if known && t == *[]u8 { diag.report(d, PtrBytes, lint.loc(v, c), "") }
    if known && t == ?int { diag.report(d, OptInt, lint.loc(v, c), "") }
    kids := ast.children(c)
    for i in 0..ast.count(kids) { walk(v, d, ast.at(kids, i)) }
}

h :: fn(p: *[]u8, q: ?int) {
    r: []u8 = p.*
}
