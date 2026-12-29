// rules: err.detail.return
// kind: compile-error
// flags: --lib
D :: struct { pub at: int }
f :: fn() -> (int, Error(D)) { return 1, ok, D.{ at = 1 } }
