// rules: std.macro.check std.macro.table std.macro.optional macro.loc.rule trap.loc.generated
// kind: test
// Failing checks: the message has the operands' source and values; the
// trap is at the invocation (for check.table, at the row).
check :: import "std/check"
sq :: fn(x: int) -> int { return x * x }
pair :: fn(a: int, b: int) { @check.eq(sq(a), b) }
scaled :: fn(k: int, a: int, b: int) { @check.eq(k * a, b) }
first :: fn(xs: []int) -> ?int {
    if len(xs) == 0 { return none }
    return xs[0]
}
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
test "table with a fixture" {
    @check.table(scaled(2),
        .{ 1, 2 },
        .{ 3, 7 })
}
test "is_none" {
    xs := [2]int.{ 4, 5 }
    @check.is_none(first(xs[..]))
}
test "is_some" {
    @check.is_some(first([]int.{}))
}
