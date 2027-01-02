// rules: ct.dep.param ct.trap.dep fn.contract.pure
// kind: compile-error
// cmd: run
// A precondition that fails for constant arguments that do not depend on
// the compile-time arguments stays an error under a run-time condition.
pick :: fn(n: int, x: int) -> int
    requires n > 0
{ return n + x }
h :: fn($T: type, deep: bool) -> int {
    y := 3
    if deep { return pick(0, y) }
    return 0
}
main :: fn(sys: *System) -> int { return h(int, false) }
