// rules: ct.dep.param ct.trap.dep
// kind: compile-error
// cmd: run
// A failing requirement of a generic called with a run-time local of a
// fixed type stays an error under a run-time condition.
sum :: fn(xs: []$T) -> T
    requires type_info(T).integer != none
{ return xs[0] }
h :: fn($U: type, deep: bool) -> f64 {
    a := [2]f64.{1.0, 2.0}
    if deep { return sum(a[..]) }
    return 0.0
}
main :: fn(sys: *System) -> int { _ = h(int, false); return 0 }
