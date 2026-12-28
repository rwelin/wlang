// rules: stmt.switch.union
// kind: compile-error
// flags: --lib
U :: union { a: int; b: int }
f :: fn(u: U) -> int {
    switch u {
    case .a(x), .b: return 1
    }
}
