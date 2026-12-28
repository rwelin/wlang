// rules: decl.binding.immutable expr.place.assign stmt.switch.union
// kind: compile-error
// flags: --lib
U :: union { a: int; b }
f :: fn(u: U) {
    switch u {
    case .a(n): n = 2
    case .b:
    }
}
