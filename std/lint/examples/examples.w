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

// An else that is meant to take every member a switch does not list,
// including those added later, carries the tag lint.intended_else:
// lint.switch_else (here enabled for this module; usually for a whole
// program with `w check --lint-add=lint.switch_else`) does not report it.
#lint lint.switch_else

Level :: enum { debug; info; warn; fail }

loud :: fn(l: Level) -> bool {
    switch l {
    case .warn, .fail: return true
    #tag lint.intended_else
    else: return false
    }
}

test "example: lint.intended_else" {
    assert(loud(.fail) && !loud(.info))
}
