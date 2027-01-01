// rules: stmt.else.return
// kind: compile-error
// flags: --lib
g :: fn() -> Error { return ok }
test "forward" {
    g() else return
}
