// rules: ct.trap.fail generic.req.inst
// kind: compile-error
// cmd: run
// A clause violated through one level of generic, in code that must
// execute: E0607 at the call in avg, with the chain to main's call.
sum :: fn(xs: []$T) -> T
    requires type_info(T).integer != none
{
    s: T = 0
    for x in xs { s += x }
    return s
}
avg :: fn(xs: []$T) -> T { return sum(xs) }
main :: fn(sys: *System) -> int {
    a := [2]f64.{1.0, 2.0}
    _ = avg(a[..])
    return 0
}
