// rules: fn.contract.pure
// kind: compile-error
// flags: --lib
S :: struct { n: int }
bump :: fn(s: *S) -> bool {
    s.n = 1
    return true
}
check :: fn(s: *S) -> bool { return bump(s) }
g :: fn(s: *S) requires check(s) {}
