// rules: assert.eval conf.impl.accept
// kind: check
// flags: --lib
f :: fn(x: int, s: string) {
    assert(x > 0)
    assert(x < 10, "x = %, s = %, 100%%", x, s)
    audit(len(s) > 0)
}
