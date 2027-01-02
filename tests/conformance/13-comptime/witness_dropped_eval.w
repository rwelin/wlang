// rules: ct.trap.fail diag.report.per_unit
// kind: compile-error
// cmd: run
// An evaluation containing a boundary call whose E0901 the unit's earlier
// error drops: the witness is reported at the other boundary call.
helper :: fn($T: type) -> int { return field_info(T, 0).offset }
other :: fn() -> int { return helper(int) }
main :: fn(sys: *System) -> int {
    y: int = "s"
    K :: #run helper(int)
    return K + other()
}
