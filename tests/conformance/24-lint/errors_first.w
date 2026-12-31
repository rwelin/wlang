// rules: lint.when
// kind: compile-error
// flags: --lib
// No lint runs when the program has an error.
lint :: import "std/lint"
diag :: import "std/diag"

#lint always

Always :: error "always"
always :: lint.Lint.{ run = run }
run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    diag.report(d, Always, lint.loc(v, lint.decls(v)[0]), "a report")
}

f :: fn() -> int { return "x" }
