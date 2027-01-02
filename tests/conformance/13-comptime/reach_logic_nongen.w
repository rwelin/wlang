// rules: stmt.reach.static expr.order.short ct.known.fold
// kind: run
// Outside generic code, the right operand of && and || that a
// comptime-known left operand excludes is not folded: it cannot fail.
K :: 0
main :: fn(sys: *System) -> int {
    x := 3
    if K != 0 && 10 / K > x { return 1 }
    if K == 0 || 10 / K > x { return 0 }
    return 2
}
