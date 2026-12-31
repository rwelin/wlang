// The examples of std/lint, shown in its reference (std/STYLE.md §11).
lint :: import "std/lint"
ast  :: import "std/ast"
diag :: import "std/diag"

// A declaration of a module named with a single letter.
ShortName :: error "a one-letter declaration name"

// Reports declarations whose name has one letter.
short_names :: lint.Lint.{ run = run_short_names }

run_short_names :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    for x in lint.decls(v) {
        if c := ast.node(x).const_decl {
            if len(ast.name(c.name)) == 1 { diag.report(d, ShortName, lint.loc(v, c.name), ast.name(c.name)) }
        }
    }
}

// This module enables its own lint and passes it.
#lint short_names
#lint lint.discarded_errors

// lint.deny makes a lint's reports errors; it runs at compile time.
denied :: fn() -> bool { return !short_names.deny && lint.deny(short_names).deny }

test "example: lint.deny" {
    assert(#run denied())
}
