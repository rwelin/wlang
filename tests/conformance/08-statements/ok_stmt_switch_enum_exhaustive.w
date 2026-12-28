// rules: stmt.switch.exhaustive conf.impl.accept
// kind: check
// flags: --lib
E :: enum { a; b; c }
f :: fn(e: E) -> int {
    switch e {
    case .a: return 1
    case .b, .c: return 2
    }
}
