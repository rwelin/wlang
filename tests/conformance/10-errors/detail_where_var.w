// rules: err.detail.where
// kind: compile-error
// flags: --lib
D :: struct { pub at: int }
f :: fn() -> int {
    e : Error(D) = ok
    _ = e
    return 0
}
