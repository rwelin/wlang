// rules: ct.trap.dep ct.trap.stmt trap.report.eval
// kind: trap
// A type function whose body traps for the instantiation reached at run
// time.
Box :: fn($T: type) -> type {
    x := field_info(T, 0).offset
    return struct { v: T }
}
f :: fn($T: type, deep: bool) -> int {
    if deep {
        b: Box(T)
        return 1
    }
    return 0
}
main :: fn(sys: *System) -> int { return f(int, true) }
