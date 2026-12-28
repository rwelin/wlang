// rules: expr.implicit.expected conf.impl.accept
// kind: check
// flags: --lib
E :: enum { red; green }
U :: union { n: int; none_v }
f :: fn(e: E) -> U {
    if e == .red { return .n(1) }
    x : E = .green
    _ = x
    return .none_v
}
