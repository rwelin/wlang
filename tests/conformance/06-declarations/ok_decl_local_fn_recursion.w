// rules: decl.order.const conf.impl.accept
// kind: check
// flags: --lib
f :: fn() -> int {
    fact :: fn(n: int) -> int {
        if n <= 1 { return 1 }
        return n * fact(n - 1)
    }
    return fact(5)
}
