// rules: stmt.switch.union
// kind: compile-error
// flags: --lib
U :: union { n: int; m: int }
f :: fn(u: U) {
    switch u {
    case .n(x), .m:
    }
}
