// rules: stmt.error.ignored_call
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() {
    g()
}
