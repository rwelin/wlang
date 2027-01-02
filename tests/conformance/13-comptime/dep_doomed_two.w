// rules: ct.trap.fail ct.must.exec
// kind: compile-error
// cmd: run
// Two doomed instantiations of one generic share the witness: one error.
first :: fn($T: type) -> int { return field_info(T, 0).offset }
main :: fn(sys: *System) -> int { return first(int) + first(bool) }
