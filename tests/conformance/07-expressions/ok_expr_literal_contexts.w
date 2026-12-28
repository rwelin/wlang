// rules: expr.expected.positions expr.untyped.default conf.impl.accept
// kind: check
// flags: --lib
f :: fn() {
    a : u8 = 255
    b : f32 = 1
    c : rune = 'x'
    d : i8 = -128
    e : ?int = 3
    g : ?int = none
    h := 1 + 2 * 3
    i : u16 = 1 + 2
    j := 2.5 * 2
    k : u8 = 'a'
    l : f64 = 1 + 3
    _ = a; _ = b; _ = c; _ = d; _ = e; _ = g; _ = h; _ = i; _ = j; _ = k; _ = l
}
