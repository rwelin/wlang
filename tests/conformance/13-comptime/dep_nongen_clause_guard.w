// rules: ct.trap.fail generic.req.inst
// kind: compile-error
// cmd: run
// A violated clause under a run-time condition of non-generic code: E0607
// at the call.
sum :: fn(xs: []$T) -> T
    requires type_info(T).integer != none
{
    s: T = 0
    for x in xs { s += x }
    return s
}
main :: fn(sys: *System) -> int {
    a := [2]f64.{1.0, 2.0}
    if len(sys.args) > 5 { _ = sum(a[..]) }
    return 0
}
