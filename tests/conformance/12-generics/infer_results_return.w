// rules: generic.infer.expected_results stmt.return.call_types
// kind: compile-error
// flags: --lib
// `return f()` binds from the function's results; a result that then
// differs is E0512.
two :: fn() -> ($T, [2]$T) {
    a: T
    b: [2]T
    return a, b
}
f :: fn() -> (int, [2]u8) { return two() }
