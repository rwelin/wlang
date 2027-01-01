// rules: type.type.no_runtime diag.report.cascade
// kind: compile-error
// a function run at compile time uses a module constant whose evaluation
// failed: the error is reported once, where it is, and the function is
// not executed
b :: fn(t: type) -> int { return 1 }
run_b :: fn() -> int { u := int; return b(u) }
M :: run_b()
a :: fn() -> int {
    return M
}
N :: a()
main :: fn(sys: *System) -> int { return N - 1 }
