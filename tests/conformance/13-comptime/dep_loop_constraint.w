// rules: ct.trap.fail generic.req.inst
// kind: compile-error
// cmd: run
// A violated clause of a call in a loop body of non-generic code: the call
// does not depend on compile-time parameters, so it is E0607 at the call.
bits :: import "std/bits"
main :: fn(sys: *System) -> int {
    xs := [3]int.{1, 2, 3}
    n := 0
    for x in xs { n += bits.popcount(x) }
    return n
}
