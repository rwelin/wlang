// rules: stmt.if.unwrap conf.impl.accept
// kind: check
// flags: --lib
f :: fn(o: ?int, p: ?*int) -> int {
    if v := o { return v }
    if q := p { return q.* }
    return 0
}
