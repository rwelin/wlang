// rules: stmt.switch.exhaustive conf.impl.accept
// kind: check
// flags: --lib
K :: 3
f :: fn(x: int) -> int {
    switch x {
    case 1, 2: return 1
    case K: return 3
    else: return 0
    }
}
