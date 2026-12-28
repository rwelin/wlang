// rules: stmt.switch.types conf.impl.accept
// kind: check
// flags: --lib
A :: error "a"
B :: error "b"
f :: fn(e: Error) -> int {
    switch e {
    case ok: return 0
    case A, B: return 1
    else: return 2
    }
}
