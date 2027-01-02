// rules: ct.trap.dep ct.trap.stmt trap.report.query
// kind: trap
// A failing local constant under a run-time condition is a trap statement.
f :: fn($t: type, deep: bool) -> int {
    if deep {
        F :: field_info(t, 0)
        return F.offset
    }
    return 0
}
main :: fn(sys: *System) -> int { return f(int, false) + f(int, true) }
