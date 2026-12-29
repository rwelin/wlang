// rules: stmt.error.ignored_call err.detail.form
// kind: compile-error
// flags: --lib
D :: struct { pub at: int }
f :: fn() -> Error(D) { return ok }
g :: fn() -> int {
    f()
    return 0
}
