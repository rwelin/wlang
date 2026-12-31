// rules: std.lint.view lex.comment.doc fn.pure.transitive
// kind: compile-error
// flags: --lib
// A lint reads doc comments (ast.doc) and purity (lint.is_pure).
lint :: import "std/lint"
ast  :: import "std/ast"
diag :: import "std/diag"

#lint check

Pure :: error "pure"
Documented :: error "documented"

check :: lint.Lint.{ run = run }

run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if c := ast.node(x).const_decl {
            n := ast.name(c.name)
            if n != "f" && n != "g" && n != "h" && n != "K" { continue }
            if lint.is_pure(v, x) { diag.report(d, Pure, lint.loc(v, x), "") }
            if ast.doc(x) != none { diag.report(d, Documented, lint.loc(v, x), "") }
        }
    }
}

// Doubles x.
f :: fn(x: int) -> int { return 2 * x }

g :: fn(p: *int) { p.* = f(1) }

// Calls g.
h :: fn() -> int {
    x := 0
    g(&x)
    return x
}

// A constant.
K :: 5
