// rules: type.array.index_ct conf.impl.accept
// kind: check
// flags: --lib
f :: fn(s: []int, x: int) -> int {
    t := s[2..1]
    return s[-1] + x / 0 + (x << 64) + len(t)
}
