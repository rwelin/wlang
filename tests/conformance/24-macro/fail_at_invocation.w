// rules: macro.fail.report
// kind: compile-error
// A failure without an `at` (or with another detail type) is reported at
// the invocation.
Never :: error "this macro always fails"
no :: fn(e: code) -> (code, Error) {
    return e, Never
}
main :: fn(sys: *System) -> int {
    _ = 1 + @no(1)
    return 0
}
