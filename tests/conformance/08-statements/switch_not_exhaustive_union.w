// rules: stmt.switch.exhaustive stmt.switch.union
// kind: compile-error
// flags: --lib
U :: union { a: int; b; c: string }
f :: fn(u: U) -> int {
    switch u {
    case .a(n): return n
    case .b: return 0
    }
    return 1
}
