// rules: ct.trap.dep ct.must.exec
// kind: compile-error
// cmd: run
// A failing local constant that must execute is an error even if unused.
f :: fn($t: type, deep: bool) -> int {
    F :: field_info(t, 0)
    return 0
}
main :: fn(sys: *System) -> int { return f(int, false) }
