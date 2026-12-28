// rules: stmt.switch.union
// kind: compile-error
// flags: --lib
U :: union { n: int; e }
f :: fn(u: U) {
    switch u {
    case .e(x):
    else:
    }
}
