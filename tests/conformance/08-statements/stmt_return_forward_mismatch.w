// rules: stmt.return.call_types
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() -> (u8, Error) { return g() }
