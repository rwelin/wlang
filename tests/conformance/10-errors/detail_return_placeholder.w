// rules: err.detail.return fn.placeholder.where
// kind: compile-error
// flags: --lib
D :: struct { pub at: int }
Bad :: error "bad"
f :: fn() -> (int, Error(D)) { return _, Bad, _ }
