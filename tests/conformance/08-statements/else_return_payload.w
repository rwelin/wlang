// rules: stmt.else.return_variant
// kind: compile-error
// flags: --lib
A :: struct { a: int }
B :: struct { b: int }
D :: union { first; a: A }
g :: fn() -> Error(B) { return ok }
f :: fn() -> Error(D) {
    g() else return .a
    return ok
}
