// rules: ct.trap.dep ct.trap.stmt trap.report.query
// kind: trap
// args: x
// The same for a postcondition.
g :: fn($T: type, x: int) -> (r: int)
    ensures r >= field_info(T, 0).offset
{ return x }
h :: fn($T: type, deep: bool) -> int {
    if deep { return g(T, 1) }
    return 0
}
main :: fn(sys: *System) -> int { return h(int, len(sys.args) > 1) }
