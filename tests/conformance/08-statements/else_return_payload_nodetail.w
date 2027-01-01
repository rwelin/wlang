// rules: stmt.else.return_variant
// kind: compile-error
// flags: --lib
A :: struct { a: int }
D :: union { first; a: A }
g :: fn() -> Error { return ok }
f :: fn() -> Error(D) {
    g() else return .a
    return ok
}
