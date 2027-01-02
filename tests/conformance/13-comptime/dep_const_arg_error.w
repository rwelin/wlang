// rules: ct.dep.param ct.trap.dep ct.typeinfo.known
// kind: compile-error
// cmd: run
// A call with constant arguments only, whose failure does not depend on
// the compile-time arguments, is an error under a run-time condition.
first :: fn($t: type, n: int) -> string { return field_info(t, 0).name }
h :: fn($U: type, deep: bool) -> int {
    if deep { return len(first(int, 5)) }
    return 0
}
main :: fn(sys: *System) -> int { return h(bool, false) }
