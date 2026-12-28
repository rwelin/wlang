// rules: stmt.define.multi
// kind: compile-error
// flags: --lib
g :: fn() -> (int, int) { return 1, 2 }
f :: fn() {
    a, b, c := g()
}
