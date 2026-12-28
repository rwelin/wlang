// rules: fn.result.names conf.impl.accept
// kind: check
// flags: --lib
divmod :: fn(a: int, b: int) -> (q: int, r: int)
    requires b != 0
    ensures q * b + r == a
{
    return a / b, a % b
}
