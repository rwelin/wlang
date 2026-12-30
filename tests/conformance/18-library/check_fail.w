// rules: std.macro.check std.macro.table macro.loc.rule trap.loc.generated
// kind: test
// Failing checks: the message has the operands' source and values; the
// trap is at the invocation (for check.table, at the row).
check :: import "std/check"
sq :: fn(x: int) -> int { return x * x }
pair :: fn(a: int, b: int) { @check.eq(sq(a), b) }
test "eq" {
    @check.eq(sq(3),   10)
}
test "ne" {
    @check.ne(1 + 1, 2)
}
test "near" {
    @check.near(1.0, 1.5, 0.25)
}
test "contains" {
    xs := [2]int.{ 1, 2 }
    @check.contains(xs, 5)
}
test "table" {
    @check.table(pair,
        .{ 2, 4 },
        .{ 3, 8 })
}
