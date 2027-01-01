// rules: ct.must.exec ct.trap.fail
// kind: compile-error
// cmd: run
// A failing query before a conditional return must execute: E0444.
first :: fn($t: type, early: bool) -> int {
    k := field_info(t, 0).offset
    if early { return 1 }
    return k
}
main :: fn(sys: *System) -> int { return first(int, len(sys.args) > 0) }
