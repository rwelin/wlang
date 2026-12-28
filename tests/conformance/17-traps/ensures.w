// rules: fn.ensures.eval trap.report.at
// kind: trap
half :: fn(n: int) -> (r: int)
    ensures r * 2 == n
{
    return n / 2
}
main :: fn(sys: *System) -> int {
    return half(4) + half(5)
}
