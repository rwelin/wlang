lint :: import "std/lint"
ast  :: import "std/ast"
diag :: import "std/diag"

// A pure callee of another module.
pub PureCall :: error "a pure call into another module"
// An impure callee of another module.
pub ImpureCall :: error "an impure call into another module"

// Reports the calls of functions of other modules.
pub calls :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) { walk(v, d, x) }
}

walk :: fn(v: *lint.View, d: *diag.Sink, c: code) {
    if ast.node(c).call != none {
        f := lint.callee(v, c)
        if ast.present(f) && lint.module_of(v, f) != lint.module(v) && lint.module_of(v, f) == "util" {
            if lint.is_pure(v, f) {
                diag.report(d, PureCall, lint.loc(v, c), "")
            } else {
                diag.report(d, ImpureCall, lint.loc(v, c), "")
            }
        }
    }
    kids := ast.children(c)
    for i in 0..ast.count(kids) { walk(v, d, ast.at(kids, i)) }
}
