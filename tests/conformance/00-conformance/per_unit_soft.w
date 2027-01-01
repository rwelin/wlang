// rules: diag.report.per_unit diag.report.soft stmt.error.ignored_call
// kind: compile-error
// flags: --lib
// after soft errors (E0501) a unit's later errors are reported, up to the
// first error that is not soft (E0450); in h the first error is not soft,
// so the E0501 after it is not reported
f :: fn() -> Error { return ok }
g :: fn() {
    f()
    f()
    x: int = "a"
    f()
    y: bool = 1
}
h :: fn() {
    x: int = "a"
    f()
}
