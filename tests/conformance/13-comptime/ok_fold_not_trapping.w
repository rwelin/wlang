// rules: ct.known.not_asserts conf.impl.accept
// kind: check
// flags: --lib
K :: 1
E1 :: error "x"
f :: fn(b: bool, s: string) -> int {
    if b {
        assert(false)
        panic("unreachable")
    }
    t := s[1..0]
    return min(K, 2) + max(K, 2) + cast(int, truncate(u8, 300)) + cast(int, bitcast(u64, 1.0) & 0) + len(error_name(E1)) + len(t)
}
