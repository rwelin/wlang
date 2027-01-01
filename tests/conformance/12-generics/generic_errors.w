// rules: generic.req.inst fn.requires.ct_params generic.body.per_inst generic.body.reach stmt.reach.static generic.infer.mismatch expr.call.args diag.format.order
// kind: compile-error
// cmd: run
// Errors of generic code: requires on compile-time parameters at the call
// site, failed inference, errors in a body with the instantiation chain,
// and a recursion that statically unreachable code ends.
Grid :: fn($W: int, $H: int) -> type
    requires W > 0 && H > 0
{
    return struct { cells: [W * H]u8 }
}
twice :: fn(x: $T) -> T { return x + x }
both :: fn(x: $T) -> T { return twice(x) }
same :: fn(a: $T, b: T) {}
elems :: fn(xs: []$T) -> int { return len(xs) }
depth :: fn($N: int) -> int {
    if N == 0 { return 0 }
    return 1 + depth(N - 1)
}
f1 :: fn() { g: Grid(0, 3) }
f2 :: fn() -> bool { return both(true) }
f3 :: fn() { same(1, "x") }
f4 :: fn() -> int { return elems(5) }
main :: fn(sys: *System) -> int { return depth(3) }
