// rules: std.lint.view
// kind: compile-error
// flags: --lib
// lint.target: what a name denotes (for a call, its callee).
lint :: import "std/lint"
ast  :: import "std/ast"
diag :: import "std/diag"
str  :: import "std/str"

#lint names

Local :: error "local"
Param :: error "param"
Decl :: error "decl"
Builtin :: error "builtin"
Module :: error "module"

names :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if c := ast.node(x).const_decl {
            if ast.name(c.name) == "t" { walk(v, d, c.value) }
        }
    }
}

walk :: fn(v: *lint.View, d: *diag.Sink, c: code) {
    at := lint.loc(v, c)
    switch lint.target(v, c) {
    case .local(n): if ast.node(n).var_decl != none { diag.report(d, Local, at, "") }
    case .param(n): if ast.node(n).param != none { diag.report(d, Param, at, "") }
    case .decl(n): if ast.node(n).const_decl != none { diag.report(d, Decl, at, "") }
    case .builtin(s): if s == "len" { diag.report(d, Builtin, at, "") }
    case .module(s): if s == "std/str" { diag.report(d, Module, at, "") }
    case .absent:
    }
    kids := ast.children(c)
    for i in 0..ast.count(kids) { walk(v, d, ast.at(kids, i)) }
}

K :: 5
NAME :: "ab"

t :: fn(p: int) -> int {
    x: int = p + K
    return x + len(NAME) + str.compare("a", "b")
}
