// rules: ct.trap.fail generic.req.inst
// kind: compile-error
// cmd: run
// A violated clause of a type function in a type position under a
// run-time condition of non-generic code: E0607 at the call.
Grid :: fn($W: int) -> type
    requires W > 0
{
    return struct { c: [W]u8 }
}
main :: fn(sys: *System) -> int {
    if len(sys.args) > 5 {
        g: Grid(0)
        return len(g.c)
    }
    return 0
}
