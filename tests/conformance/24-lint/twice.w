// rules: lint.enable diag.format.order
// kind: compile-error
// flags: --lib
// The same lint enabled twice runs once; enabled as an error too, its
// report at the same place is one line, and an error.
lint :: import "std/lint"
diag :: import "std/diag"

#lint always
#lint always
#lint lint.deny(always)

Always :: error "always"
always :: lint.Lint.{ run = run }
run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    diag.report(d, Always, lint.loc(v, lint.decls(v)[0]), "a report")
}
