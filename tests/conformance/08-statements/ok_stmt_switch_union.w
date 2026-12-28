// rules: stmt.switch.union conf.impl.accept
// kind: check
// flags: --lib
U :: union { n: int; s: string; e }
f :: fn(u: U, p: *U) -> int {
    switch u {
    case .n(v): return v
    case .s(t): return len(t)
    case .e: return 0
    }
}
g :: fn(p: *U) -> int {
    switch p {
    case .n(v): return v
    else: return 0
    }
}
