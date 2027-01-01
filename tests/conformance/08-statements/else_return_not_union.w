// rules: stmt.else.return_variant
// kind: compile-error
// flags: --lib
A :: struct { a: int }
g :: fn() -> Error(A) { return ok }
f :: fn() -> Error(A) {
    g() else return .a
    return ok
}
