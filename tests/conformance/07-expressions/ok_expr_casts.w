// rules: expr.conv.table expr.conv.cast_identity conf.impl.accept
// kind: check
// flags: --lib
E :: enum u8 { a; b }
D :: distinct int
f :: fn(x: int, y: f64, e: E, r: rune, b: bool, d: D) -> int {
    a := cast(u8, x) + cast(u8, e)
    c := cast(f32, x) + cast(f32, y)
    g := cast(E, 1)
    h := cast(rune, 65)
    _ = h < r
    i := cast(int, b) + cast(int, d) + cast(int, h)
    j := cast(D, x)
    k := bitcast(u64, y)
    l := truncate(u8, x)
    _ = g; _ = j; _ = k
    return cast(int, a) + cast(int, c) + i + cast(int, l)
}
