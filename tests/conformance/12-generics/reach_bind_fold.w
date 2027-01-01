// rules: stmt.if.static stmt.reach.static
// kind: run
// A comptime-known `if v := e` binding is a constant only where it depends
// on a compile-time parameter; in main it is a binding, and the division
// is a run-time operation that is not executed.
K : ?int : 1
main :: fn(sys: *System) -> int {
    if n := K {
        if len(sys.args) > 5 { return 10 / (n - 1) }
    }
    return 0
}
