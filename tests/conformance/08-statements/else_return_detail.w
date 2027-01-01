// rules: stmt.else.return err.detail.forward
// kind: compile-error
// flags: --lib
A :: struct { a: int }
B :: struct { b: int }
g :: fn() -> (int, Error(A)) { return 1, ok }
f :: fn() -> (int, Error(B)) {
    x := g() else return
    return x, ok
}
