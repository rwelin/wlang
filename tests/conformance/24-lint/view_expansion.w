// rules: std.lint.view std.lint.loc macro.loc.rule
// kind: compile-error
// flags: --lib
// lint.decls lists the module's items as written (an invocation, not the
// declarations it splices); lint.expansion gives the spliced code, which
// is checked code: located by macro.loc.rule and typed.
lint :: import "std/lint"
ast  :: import "std/ast"
diag :: import "std/diag"

#lint expansions

Listed :: error "a generated declaration among the items"
Generated :: error "a generated declaration"
TwoStatements :: error "an expansion of two statements"
IsInt :: error "an int expression"

expansions :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if c := ast.node(x).const_decl {
            if ast.name(c.name) == "made" { diag.report(d, Listed, lint.loc(v, x), "") }
            if ast.name(c.name) == "use" { walk(v, d, c.value) }
        }
        if ast.node(x).macro_call != none {
            e := lint.expansion(v, x)
            for i in 0..ast.count(e) {
                if g := ast.node(ast.at(e, i)).const_decl { diag.report(d, Generated, lint.loc(v, g.name), "") }
            }
        }
    }
}

walk :: fn(v: *lint.View, d: *diag.Sink, c: code) {
    if ast.node(c).macro_call != none {
        e := lint.expansion(v, c)
        if b := ast.node(e).block {
            if ast.count(b) == 2 { diag.report(d, TwoStatements, lint.loc(v, c), "") }
        }
        walk(v, d, e)
        return
    }
    t, known := lint.expr_type(v, c)
    if known && t == int && ast.node(c).call != none { diag.report(d, IsInt, lint.loc(v, c), "") }
    kids := ast.children(c)
    for i in 0..ast.count(kids) { walk(v, d, ast.at(kids, i)) }
}

gen :: fn(name: code) -> code { return #quote { $(name) :: fn() -> int { return 1 } } }
twice :: fn(e: code) -> code { return #quote { _ = $(e); _ = $(e) } }

@gen(made)

use :: fn() -> int {
    @twice(made())
    return 0
}
