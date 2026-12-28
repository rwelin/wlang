// rules: expr.assignable
// kind: compile-error
// flags: --lib
g :: fn() -> (int, Error) { return 1, ok }
f :: fn() {
    a : u8 = 1
    a, err := g()
    _ = err
}
