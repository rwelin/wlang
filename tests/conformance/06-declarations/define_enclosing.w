// rules: stmt.define.enclosing decl.shadow.local
// kind: compile-error
// flags: --lib
two :: fn() -> (int, int) { return 1, 2 }
f :: fn() {
    a := 0
    {
        a, b := two()
        _ = b
    }
}
