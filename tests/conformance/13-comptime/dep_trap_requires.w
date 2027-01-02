// rules: ct.trap.dep ct.trap.stmt trap.report.query
// kind: trap
// args: x
// A precondition whose evaluation traps for the instantiation's
// compile-time arguments is a trap statement in its place: it traps when
// it runs.
g :: fn($T: type, x: int) -> int
    requires x >= field_info(T, 0).offset
{ return x }
h :: fn($T: type, deep: bool) -> int {
    if deep { return g(T, 1) }
    return 0
}
main :: fn(sys: *System) -> int { return h(int, len(sys.args) > 1) }
