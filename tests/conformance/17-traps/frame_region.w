// rules: mem.box.exhausted limit.rt.frames trap.msg.impl_defined
// kind: trap
deep :: fn(n: int) -> int {
    big: [100000]int
    big[n % 100000] = n
    s := big[..]
    if n == 0 { return s[0] }
    return deep(n - 1) + 1
}
main :: fn(sys: *System) -> int {
    return deep(1000)
}
