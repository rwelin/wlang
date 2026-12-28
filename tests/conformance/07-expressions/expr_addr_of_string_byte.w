// rules: expr.addr.forbidden
// kind: compile-error
// flags: --lib
f :: fn(s: string) -> *u8 {
    t := s
    return &t[0]
}
