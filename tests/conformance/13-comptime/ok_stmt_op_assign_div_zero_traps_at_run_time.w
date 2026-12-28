// rules: ct.known.not_asserts conf.impl.accept
// kind: check
// flags: --lib
f :: fn() {
    a := 1
    a /= 0
    a <<= 64
}
