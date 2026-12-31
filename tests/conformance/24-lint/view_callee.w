// rules: std.lint.view
// kind: compile-error
// flags: --lib
// lint.callee: the declaration of the function a call calls directly (of
// the generic for an instantiation); absent through a function value and
// for a function literal; lint.is_builtin_call for builtins.
lint :: import "std/lint"
ast  :: import "std/ast"
diag :: import "std/diag"

#lint calls

Helper :: error "helper"
Gen :: error "gen"
Builtin :: error "builtin"
Indirect :: error "not direct"

calls :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if c := ast.node(x).const_decl {
            if ast.name(c.name) == "use" { walk(v, d, c.value) }
        }
    }
}

walk :: fn(v: *lint.View, d: *diag.Sink, c: code) {
    if ast.node(c).call != none {
        at := lint.loc(v, c)
        f := lint.callee(v, c)
        if ast.present(f) {
            name := ast.name(unwrap(ast.node(f).const_decl).name)
            if name == "helper" { diag.report(d, Helper, at, "") }
            if name == "gen" { diag.report(d, Gen, at, "") }
        } else if lint.is_builtin_call(v, c) {
            diag.report(d, Builtin, at, "")
        } else {
            diag.report(d, Indirect, at, "")
        }
    }
    kids := ast.children(c)
    for i in 0..ast.count(kids) { walk(v, d, ast.at(kids, i)) }
}

helper :: fn(x: int) -> int { return x }
gen :: fn(x: $T) -> T { return x }

use :: fn(f: fn(x: int) -> int) -> int {
    return helper(1) + gen(2) + f(3) + len("ab") + (fn(y: int) -> int { return y })(4)
}
