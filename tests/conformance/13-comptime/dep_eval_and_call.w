// rules: ct.trap.fail
// kind: compile-error
// cmd: run
// One failing instantiation reached by an evaluated position and by a
// run-time call: the evaluation's report stands for both (one E0901).
first_name :: fn($t: type) -> string { return field_info(t, 0).name }
N :: len(first_name(int))
main :: fn(sys: *System) -> int {
    s := first_name(int)
    return N + len(s)
}
