// rules: lint.severity diag.lint.status diag.report.status build.driver.flags
// kind: compile-error
// cmd: run
// flags: --lint=deny
// With --lint=deny every lint diagnostic is an error: status 1, no run.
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
