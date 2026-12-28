// rules: stmt.switch.exhaustive
// kind: compile-error
// flags: --lib
U :: union { n: int; s: string; e }
f :: fn(u: U) {
    switch u {
    case .n(v):
    case .e:
    }
}
