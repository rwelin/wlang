// rules: fn.contract.pure
// kind: compile-error
// flags: --lib
set :: fn(xs: []int) -> bool {
    ys := xs
    ys[0] = 1
    return true
}
g :: fn(xs: []int) requires set(xs) {}
