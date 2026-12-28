// rules: stmt.switch.exhaustive conf.impl.accept
// kind: check
// flags: --lib
f :: fn(b: bool) -> int {
    switch b {
    case true: return 1
    case false: return 0
    }
}
