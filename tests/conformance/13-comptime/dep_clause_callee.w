// rules: ct.trap.dep ct.trap.stmt fn.contract.pure
// kind: run
// A dependent precondition of a callee, under a run-time condition, is not
// an error.
g :: fn($T: type, x: int) -> int
    requires x >= field_info(T, 0).offset
{ return x }
h :: fn($T: type, deep: bool) -> int {
    if deep { return g(T, 1) }
    return 0
}
main :: fn(sys: *System) -> int { return h(int, false) }
