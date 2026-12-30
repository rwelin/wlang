// rules: v0.later.report
// kind: compile-error
// flags: --lib
// A macro invocation in statement position.
test "sum" {
    @check.eq(sum(.{1, 2, 3}), 6)
}
