// rules: std.lint.view decl.tag.inert decl.tag.form
// kind: compile-error
// flags: --lib
// lint.tag and lint.has_tag read the tags of a case clause, in order.
lint :: import "std/lint"
ast  :: import "std/ast"
diag :: import "std/diag"

#lint tagged

Level :: struct { n: int }
Marker :: struct {}

High :: error "level above 1"
Marked :: error "marked"

tagged :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) { walk(v, d, x) }
}

walk :: fn(v: *lint.View, d: *diag.Sink, c: code) {
    if ast.node(c).case_clause != none {
        if l := lint.tag(v, c, Level) {
            if l.n > 1 { diag.report(d, High, lint.loc(v, c), "") }
        }
        if lint.has_tag(v, c, Marker) { diag.report(d, Marked, lint.loc(v, c), "") }
    }
    kids := ast.children(c)
    for i in 0..ast.count(kids) { walk(v, d, ast.at(kids, i)) }
}

f :: fn(x: int, $T: type) -> int {
    switch x {
    #tag Level.{ n = 2 }
    case 1: return 1
    #tag Marker.{}
    #tag Level.{ n = 1 }
    #tag Level.{ n = 5 }
    case 2: return 2
    else: return 0
    }
}

g :: fn(x: int) -> int {
    return f(x, int) + f(x, bool)
}
