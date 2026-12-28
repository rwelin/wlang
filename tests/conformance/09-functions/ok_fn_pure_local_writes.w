// rules: fn.pure.local conf.impl.accept
// kind: check
// flags: --lib
S :: struct { a: [4]int; n: int }
valid :: fn(xs: []int, s: *S) -> bool {
    t := 0
    local : S
    local.a[1] = 2
    local.n += 1
    for x in xs { t += x }
    return t + s.n + local.n > 0
}
rec_a :: fn(n: int) -> bool {
    if n == 0 { return true }
    return rec_b(n - 1)
}
rec_b :: fn(n: int) -> bool { return rec_a(n) }
g :: fn(xs: []int, s: *S)
    requires valid(xs, s)
    requires rec_a(3)
{
    assert(valid(xs, s), "bad %", len(xs))
}
