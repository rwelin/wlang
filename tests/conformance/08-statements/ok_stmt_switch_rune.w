// rules: stmt.switch.types conf.impl.accept
// kind: check
// flags: --lib
f :: fn(c: rune) -> int {
    switch c {
    case 'a', 'b': return 1
    else: return 0
    }
}
