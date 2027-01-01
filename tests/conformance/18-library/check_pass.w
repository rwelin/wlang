// rules: std.macro.check std.macro.table std.macro.optional
// kind: test
// The std/check macros: passing checks, each operand evaluated once.
check :: import "std/check"
sq :: fn(x: int) -> int { return x * x }
pair :: fn(a: int, b: int) { @check.eq(sq(a), b) }
// a fixture: the first argument of every row's call
scaled :: fn(k: int, a: int, b: int) { @check.eq(k * a, b) }
find :: fn(xs: []int, x: int) -> ?int {
    for v, i in xs {
        if v == x { return i }
    }
    return none
}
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
    @check.table(scaled(sq(2)), .{ 1, 4 }, .{ 3, 12 })
    ys := [3]int.{ 5, 6, 7 }
    @check.is_none(find(ys[..], 9))
    @check.is_some(find(ys[..], 6))
}
