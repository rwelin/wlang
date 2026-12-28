// rules: stmt.assign.compound conf.impl.accept
// kind: check
// flags: --lib
f :: fn() -> int {
    a := 1
    a += 2; a -= 1; a *= 3; a /= 2; a %= 5
    a +%= 1; a -%= 1; a *%= 2
    a &= 7; a |= 8; a ^= 1; a <<= 2; a >>= 1
    b : f64 = 1
    b += 2.5
    return a
}
