// rules: type.type.no_runtime diag.report.cascade
// kind: compile-error
// a local constant evaluated at compile time calls a function with an
// error (a `type` variable): the error is reported once, at that variable,
// and the function holding the constant, itself run at compile time, is
// not executed
b :: fn(t: type) -> int { return 1 }
run_b :: fn() -> int { u := int; return b(u) }
a :: fn() -> int {
    K :: run_b()
    return K
}
N :: a()
main :: fn(sys: *System) -> int { return N - 1 }
