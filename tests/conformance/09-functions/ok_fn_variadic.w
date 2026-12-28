// rules: fn.variadic.slice fn.variadic.listing conf.impl.accept
// kind: check
// flags: --lib
sum :: fn(xs: ..int) -> int {
    t := 0
    for x in xs { t += x }
    return t
}
pre :: fn(k: string, xs: ..u8) -> int { return len(k) + len(xs) }
f :: fn(s: []int, b: []u8) -> int {
    return sum() + sum(1) + sum(1, 2, 3) + sum(..s) + pre("a") + pre("a", 1, 2) + pre("b", ..b)
}
