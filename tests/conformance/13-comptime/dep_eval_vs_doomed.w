// rules: ct.trap.fail trap.report.query.computed
// kind: compile-error
// cmd: run
// A failing instantiation reached only by an evaluated position: the
// evaluation reports it (one E0901), with the query's report.
first_name :: fn($t: type) -> string { return field_info(t, 0).name }
N :: len(first_name(int))
main :: fn(sys: *System) -> int { return N }
