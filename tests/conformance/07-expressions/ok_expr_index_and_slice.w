// rules: expr.index.types expr.slice.types conf.impl.accept
// kind: check
// flags: --lib
f :: fn(a: [4]int, s: []u8, str: string, p: *[4]int) -> int {
    x := a[1] + p[2] + cast(int, s[0]) + cast(int, str[0])
    t := s[1..]
    u := str[..2]
    arr := a
    v := arr[1..3]
    w := p[..]
    return x + len(t) + len(u) + len(v) + len(w)
}
