// rules: lint.enable lint.when lint.report diag.lint.format diag.code.one std.lint.loc
// kind: compile-error
// flags: --lib
// A lint diagnostic is PATH:LINE:COL: NAME, where NAME is the canonical
// name of the reported error constant; reports are warnings (status 0).
lint :: import "std/lint"
ast  :: import "std/ast"
diag :: import "std/diag"

#lint every_fn

// A function declaration of the module.
FnDecl :: error "a function"

every_fn :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if c := ast.node(x).const_decl {
            if ast.node(c.value).fn_expr != none { diag.report(d, FnDecl, lint.loc(v, c.name), "a function") }
        }
    }
}

one :: fn() -> int { return 1 }
  two :: fn() -> int { return 2 }
three :: 3
