// rules: fn.pure.transitive fn.contract.pure
// kind: compile-error
// flags: --lib
// odd is locally impure (it writes through a parameter), so even, which
// calls it, is impure too
even :: fn(n: int, p: *int) -> bool {
    if n == 0 { return true }
    return odd(n - 1, p)
}
odd :: fn(n: int, p: *int) -> bool {
    p.* = n
    if n == 0 { return false }
    return even(n - 1, p)
}
f :: fn(k: int) {
    x := 0
    assert(even(k, &x))
}
