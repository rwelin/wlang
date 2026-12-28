// rules: stmt.switch.exhaustive
// kind: compile-error
// flags: --lib
E :: enum { a; b; c }
f :: fn(e: E) -> int {
    switch e {
    case .a: return 1
    case .c: return 2
    }
    return 0
}
