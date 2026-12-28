// rules: type.union.inspect conf.impl.accept
// kind: check
// flags: --lib
U :: union { n: int; s: string }
f :: fn(u: U) -> int {
    if v := u.n { return v }
    return 0
}
