// rules: lint.severity diag.lint.status diag.report.status
// kind: compile-error
// cmd: run
// A lint enabled with lint.deny reports errors: status 1, no run.
lint :: import "std/lint"
diag :: import "std/diag"
fmt  :: import "std/fmt"

#lint lint.deny(always)

Always :: error "always"
always :: lint.Lint.{ run = run }
run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    diag.report(d, Always, lint.loc(v, lint.decls(v)[0]), "a report")
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "ran\n")
    return 3
}
