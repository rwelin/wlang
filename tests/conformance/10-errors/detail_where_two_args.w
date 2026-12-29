// rules: err.detail.where
// kind: compile-error
// flags: --lib
D :: struct { pub at: int }
f :: fn() -> Error(D, D) { return ok }
