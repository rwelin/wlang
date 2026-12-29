// rules: err.detail.where
// kind: compile-error
// flags: --lib
D :: struct { pub at: int }
S :: struct { pub e: Error(D) }
f :: fn() -> (Error(D), int) { return ok, 0 }
