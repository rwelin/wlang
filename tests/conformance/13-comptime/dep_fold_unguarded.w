// rules: ct.trap.fail ct.must.exec trap.report.query
// kind: compile-error
// cmd: run
// A failing query that must execute in an instantiation: E0444 at the
// query, with the chain.
first_name :: fn($T: type) -> string { return field_info(T, 0).name }
main :: fn(sys: *System) -> int { return len(first_name(int)) }
