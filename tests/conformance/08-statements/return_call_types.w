// rules: stmt.return.call_types
// kind: compile-error
// flags: --lib
g :: fn() -> (int, string) { return 1, "a" }
f :: fn() -> (int, int) { return g() }
