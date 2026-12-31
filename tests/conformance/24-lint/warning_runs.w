// rules: diag.lint.status lint.severity lint.no_effect
// kind: compile-error
// cmd: run
// A warning leaves the exit status 0, and the program runs.
lint :: import "std/lint"
diag :: import "std/diag"
fmt  :: import "std/fmt"

#lint always

Always :: error "always"
always :: lint.Lint.{ run = run }
run :: fn(v: *lint.View, a: *Allocator, d: *diag.Sink) {
    diag.report(d, Always, lint.loc(v, lint.decls(v)[0]), "a report")
}

main :: fn(sys: *System) -> int {
    _ = fmt.print(sys.stdout, "ran\n")
    return 3
}
