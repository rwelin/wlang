// rules: err.detail.type
// kind: compile-error
// flags: --lib
// the detail type is checked per instantiation
g :: fn($D: type, x: int) -> (int, Error(D)) { return x, ok }
D :: struct { pub p: *int }
f :: fn() -> int {
    a, _ := g(int, 1)
    b, _ := g(D, 2)
    return a + b
}
