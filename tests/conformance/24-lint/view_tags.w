// rules: std.lint.view decl.tag.inert
// kind: compile-error
// flags: --lib
// lint.tag and lint.has_tag read the tags of a declaration.
lint :: import "std/lint"
ast  :: import "std/ast"
diag :: import "std/diag"

#lint tagged

Level :: struct { n: int }
Marker :: struct {}
marker :: Marker.{}

High :: error "level above 1"
Marked :: error "marked"

tagged :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if c := ast.node(x).const_decl {
            if l := lint.tag(v, x, Level) {
                if l.n > 1 { diag.report(d, High, lint.loc(v, c.name), "") }
            }
            if lint.has_tag(v, x, Marker) { diag.report(d, Marked, lint.loc(v, c.name), "") }
        }
    }
}

#tag Level.{ n = 2 }
#tag marker
a :: fn() {}

#tag Level.{ n = 1 }
b :: fn() {}

#tag 7
#tag Level.{ n = 3 }
#tag Level.{ n = 0 }
c :: 1

d :: 2
