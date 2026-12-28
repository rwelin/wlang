// rules: fn.contract.pure
// kind: compile-error
// flags: --lib
inc :: fn(p: *int) -> bool {
    q := p
    q.* = 1
    return true
}
g :: fn(p: *int) requires inc(p) {}
