// rules: trap.report.query.computed trap.report.eval ct.trap.stmt
// kind: trap
// args: x
// A failing query computed when a compile-time-only function is executed
// reports in the form of a run-time query trap, here copied into the trap
// statement that the failing evaluation becomes under a run-time condition.
P :: struct { a: int }
nth :: fn(t: type, i: int) -> string { return field_info(t, i).name }
f :: fn($T: type, deep: bool) -> int {
    if deep {
        K :: nth(T, 3)
        return len(K)
    }
    return 0
}
main :: fn(sys: *System) -> int { return f(P, false) + f(P, len(sys.args) > 1) }
