// rules: stmt.switch.dup
// kind: compile-error
// flags: --lib
E :: enum { a; b }
f :: fn(e: E) {
    switch e {
    case .a:
    case .a, .b:
    }
}
