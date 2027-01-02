// rules: ct.trap.dep ct.must.exec
// kind: compile-error
// cmd: run
// A failing local constant that must execute is an error.
f :: fn($t: type, deep: bool) -> int {
    F :: field_info(t, 0)
    if deep { return F.offset }
    return 0
}
main :: fn(sys: *System) -> int { return f(int, false) }
