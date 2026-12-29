// rules: err.detail.return
// kind: compile-error
// flags: --lib
D :: struct { pub at: int }
Bad :: error "bad"
f :: fn() -> Error(D) { return Bad, 3 }
