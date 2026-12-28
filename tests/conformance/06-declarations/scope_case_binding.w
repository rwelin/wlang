// rules: decl.scope.bindings decl.scope.undefined
// kind: compile-error
// flags: --lib
U :: union { a: int; b }
f :: fn(u: U) -> int {
    switch u {
    case .a(n): return n
    case .b: return n
    }
}
