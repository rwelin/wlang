// rules: lint.when ct.trap.error diag.lint.format diag.format.order
// kind: compile-error
// flags: --lib
// A lint that traps is E0901 at the #lint operand; it is sorted with the
// warnings of the other lints, by location and then by code or name.
lint :: import "std/lint"
diag :: import "std/diag"

#lint first
#lint crashes
#lint second

First :: error "first"
Second :: error "second"
first :: lint.Lint.{ run = run_first }
second :: lint.Lint.{ run = run_second }
crashes :: lint.Lint.{ run = run_crash }

run_first :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    diag.report(d, First, lint.loc(v, lint.decls(v)[1]), "first")
    diag.report(d, Second, lint.loc(v, lint.decls(v)[1]), "second, from first")
}
run_second :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    diag.report(d, Second, lint.loc(v, lint.decls(v)[1]), "second")
    diag.report(d, First, lint.loc(v, lint.decls(v)[0]), "first, from second")
}
run_crash :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    xs := lint.decls(v)
    diag.report(d, First, lint.loc(v, xs[len(xs)]), "out of range")
}
