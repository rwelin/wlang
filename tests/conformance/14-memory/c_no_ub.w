// rules: ctarget.no_c_ub obs.behaviour.same trap.exit.status
// kind: c-run
// the overflow check precedes the C addition
main :: fn(sys: *System) -> int {
    x := 9223372036854775807
    return x + 1
}
