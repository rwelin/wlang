// rules: ct.trap.fail diag.report.per_unit
// kind: compile-error
// cmd: run
// An unrelated error in a unit with an evaluated boundary call that the
// evaluation does not reach: the run-time call's witness is still reported.
helper :: fn($T: type) -> int { return field_info(T, 0).offset }
no :: fn() -> bool { return false }
g :: fn() -> bool {
    y: int = "s"
    return #run (no() && helper(int) == 0)
}
main :: fn(sys: *System) -> int { return helper(int) }
