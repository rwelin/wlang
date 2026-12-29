// rules: err.detail.where
// kind: compile-error
// flags: --lib
D :: struct { pub at: int }
f :: fn(e: Error(D)) -> int { return 0 }
