// rules: assert.audit ct.trap.stmt
// kind: run
// flags: --audit=off
// A disabled audit that is a trap statement is not evaluated.
f :: fn($T: type) -> int {
    audit(field_info(T, 0).offset == 0)
    return 3
}
g :: fn(k: int) -> int {
    audit(k == 1)
    return 4
}
main :: fn(sys: *System) -> int { return f(int) + g(2) }
