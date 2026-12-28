// rules: limit.rt.calls trap.msg.impl_defined
// kind: trap
down :: fn(n: int) -> int {
    if n == 0 { return 0 }
    return down(n + 1) + 1
}
main :: fn(sys: *System) -> int {
    return down(1)
}
