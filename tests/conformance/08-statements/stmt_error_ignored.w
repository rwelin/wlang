// rules: stmt.error.ignored_call
// kind: compile-error
// flags: --lib
g :: fn() -> Error { return ok }
f :: fn() { g() }
