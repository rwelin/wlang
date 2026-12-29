// rules: err.detail.identity expr.assignable
// kind: compile-error
// flags: --lib
D :: struct { pub at: int }
f :: fn() -> Error(D) { return ok }
g :: fn() -> int {
    h : fn() -> Error = f
    return 0
}
