// rules: err.detail.return stmt.return.count
// kind: compile-error
// flags: --lib
// a detail operand needs an error function; at most one
D :: struct { pub at: int }
Bad :: error "bad"
f :: fn() -> (int, bool) { return 1, true, D.{} }
g :: fn() -> (int, Error(D)) { return _, Bad, D.{}, D.{} }
