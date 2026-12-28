// rules: stmt.switch.union
// kind: compile-error
// flags: --lib
U :: union { a: int; b }
f :: fn(u: U) -> int {
    switch u {
    case .a: return 1
    case .b(x): return 2
    }
}
