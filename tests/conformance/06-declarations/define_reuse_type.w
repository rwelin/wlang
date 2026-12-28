// rules: stmt.define.reuse expr.assignable
// kind: compile-error
// flags: --lib
two :: fn() -> (int, string) { return 1, "x" }
f :: fn() {
    a := true
    a, b := two()
    _ = b
}
