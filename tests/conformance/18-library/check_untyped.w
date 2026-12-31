// rules: std.macro.check
// kind: test
// An untyped literal operand takes the type of the other operand, as in
// `x == 1`.
check :: import "std/check"
test "untyped" {
    x : u8 = 1
    @check.eq(x, 1)
    @check.eq(1, x)
    @check.ne(x, (2))
    z : i8 = -3
    @check.eq(z, -(3))
    y : f32 = 0.5
    @check.near(y, 0.5, 0.01)
    @check.near(0.5, y, 0.01)
    bs := [3]u8.{ 1, 2, 3 }
    @check.contains(bs, 2)
    rs := [2]u32.{ 'a', 'b' }
    @check.contains(rs[..], 'b')
}
