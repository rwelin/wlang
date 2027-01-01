// rules: ct.trap.fail
// kind: compile-error
// cmd: run
// Two doomed instantiations with one root witness: one report, at the
// first boundary call.
first_name :: fn($t: type) -> string { return field_info(t, 0).name }
helper :: fn($t: type) -> int { return len(first_name(t)) }
main :: fn(sys: *System) -> int {
    n := helper(int)
    return n + len(first_name(int))
}
