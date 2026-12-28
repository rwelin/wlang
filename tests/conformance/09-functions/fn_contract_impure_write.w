// rules: fn.contract.pure
// kind: compile-error
// flags: --lib
S :: struct { n: int }
bump :: fn(s: *S) -> bool {
    s.n += 1
    return true
}
g :: fn(s: *S) requires bump(s) {}
