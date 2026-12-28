// rules: stmt.assign.order conf.impl.accept
// kind: check
// flags: --lib
g :: fn() -> (int, string) { return 1, "a" }
f :: fn() {
    a := 0
    s := ""
    a, s = g()
    a, _ = g()
    x, y := 1, 2
    x, y = y, x
    _ = s
}
