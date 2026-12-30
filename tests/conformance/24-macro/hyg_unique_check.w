// rules: macro.hyg.unique std.macro.check
// kind: test
// Two @check.eq in one block each declare their own left and right.
check :: import "std/check"
test "twice" {
    left := 10
    @check.eq(left, 10)
    @check.eq(left + 1, 11)
}
