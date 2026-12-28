// rules: fn.requires.eval trap.report.called_from
// kind: trap
sqrt_int :: fn(n: int) -> int
    requires n >= 0
{
    r := 0
    while (r + 1) * (r + 1) <= n { r += 1 }
    return r
}
main :: fn(sys: *System) -> int {
    a := sqrt_int(17)
    b := sqrt_int(a - 10)
    return b
}
