// rules: type.fn.identity expr.assignable
// kind: compile-error
// flags: --lib
g :: unsafe fn(x: int) -> int { return x }
f :: fn() {
    h : fn(x: int) -> int = g
    _ = h
}
