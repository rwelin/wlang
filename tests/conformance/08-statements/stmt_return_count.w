// rules: stmt.return.count
// kind: compile-error
// flags: --lib
f :: fn() -> (int, int) { return 1 }
