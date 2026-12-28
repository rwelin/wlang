// rules: stmt.defer.no_return
// kind: compile-error
// flags: --lib
f :: fn() {
    defer { return }
}
