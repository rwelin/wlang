// rules: stmt.error.unread_var
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() -> int {
    n, err := g()
    return n
}
