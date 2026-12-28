// rules: expr.call.callee conf.impl.accept
// kind: check
// flags: --lib
add :: fn(a: int, b: int) -> int { return a + b }
twice :: fn(f: fn(x: int) -> int, x: int) -> int { return f(f(x)) }
inc :: fn(x: int) -> int { return x + 1 }
f :: fn() -> int {
    g := inc
    return add(1, 2) + twice(inc, 3) + g(4) + twice(fn(y: int) -> int { return y * 2 }, 1)
}
