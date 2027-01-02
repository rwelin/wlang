// rules: ct.trap.dep ct.must.exec trap.report.eval
// kind: compile-error
// cmd: run
// The same precondition where it must execute is an error.
g :: fn($T: type, x: int) -> int
    requires x >= field_info(T, 0).offset
{ return x }
h :: fn($T: type, deep: bool) -> int {
    if deep { return g(T, 1) }
    return 0
}
main :: fn(sys: *System) -> int { return g(int, 1) }
