// rules: std.macro.check std.macro.table
// kind: test
// The std/check macros: passing checks, each operand evaluated once.
check :: import "std/check"
sq :: fn(x: int) -> int { return x * x }
pair :: fn(a: int, b: int) { @check.eq(sq(a), b) }
bump :: fn(n: *int) -> int {
    n.* += 1
    return n.*
}
test "pass" {
    n := 0
    @check.eq(bump(&n), 1)
    @check.eq(n, 1)
    @check.ne(sq(2), 5)
    @check.near(0.1 + 0.2, 0.3, 0.000001)
    xs := [3]string.{ "a", "b", "c" }
    @check.contains(xs[..], "b")
    @check.contains(xs, "c")
    @check.table(pair, .{ 2, 4 }, .{ 3, 9 }, .{ -1, 1 })
}
