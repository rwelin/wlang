// rules: stmt.switch.union conf.impl.accept
// kind: check
// flags: --lib
U :: union { n: int; e }
f :: fn(u: U) -> int {
    switch u {
    case .n(_): return 1
    case .e: return 0
    }
}
