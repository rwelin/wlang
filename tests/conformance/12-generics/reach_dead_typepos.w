// rules: stmt.reach.static
// kind: run
// Statically unreachable code of a non-generic function is checked, but
// its failing evaluations and clauses are not errors.
Grid :: fn($W: int) -> type
    requires W > 0
{
    return struct { c: [W]u8 }
}
f :: fn() -> int { return 0 }
main :: fn(sys: *System) -> int {
    if false {
        g: Grid(0)
        K :: 10 / f()
        a: [K]int
        return len(g.c) + len(a)
    }
    return 0
}
