// rules: stmt.defer.no_return
// kind: compile-error
// flags: --lib
f :: fn() -> int {
    defer { return 1 }
    return 0
}
