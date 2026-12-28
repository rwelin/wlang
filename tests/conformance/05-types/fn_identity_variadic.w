// rules: type.fn.identity fn.variadic.slice expr.assignable
// kind: compile-error
// flags: --lib
g :: fn(xs: ..int) -> int { return len(xs) }
f :: fn() {
    h : fn(xs: []int) -> int = g
    _ = h
}
