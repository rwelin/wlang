// rules: ct.dep.param ct.trap.dep ct.typeinfo.known
// kind: compile-error
// cmd: run
// A run-time argument of type U passed to a non-$ parameter whose type is
// not a pattern does not make the call dependent: it stays an error.
first :: fn($t: type, n: int) -> string { return field_info(t, 0).name }
h :: fn($U: type, deep: bool, k: U) -> int {
    if deep { return len(first(int, cast(int, k))) }
    return 0
}
main :: fn(sys: *System) -> int { return h(int, false, 1) }
