// rules: expr.assignable
// kind: compile-error
// flags: --lib
sum :: fn(xs: ..int) -> int { return 0 }
f :: fn() -> int {
    g : fn(xs: []int) -> int = sum
    return 0
}
