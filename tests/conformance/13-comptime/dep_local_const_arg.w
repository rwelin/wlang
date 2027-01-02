// rules: ct.dep.param ct.trap.dep ct.typeinfo.known
// kind: compile-error
// cmd: run
// A call whose failure does not depend on the instantiation's compile-time
// arguments stays an error under a run-time condition: a local variable
// that does not depend on them passed to a non-$ parameter does not make
// the call dependent.
first :: fn($t: type, n: int) -> string { return field_info(t, 0).name }
h :: fn($U: type, deep: bool) -> int {
    x := 5
    if deep { return len(first(int, x)) }
    return 0
}
main :: fn(sys: *System) -> int { return h(bool, false) }
