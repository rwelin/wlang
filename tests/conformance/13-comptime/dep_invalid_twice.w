// rules: ct.trap.fail generic.req.inst
// kind: compile-error
// cmd: run
// An invalid instantiation reached by two boundary calls: E0607 at each.
sum :: fn(xs: []$T) -> T
    requires type_info(T).integer != none
{
    return xs[0]
}
first :: fn(a: []f64) -> f64 { return sum(a) }
second :: fn(a: []f64) -> f64 { return sum(a[1..]) }
main :: fn(sys: *System) -> int {
    a := [2]f64.{1.0, 2.0}
    _ = first(a[..]) + second(a[..])
    return 0
}
