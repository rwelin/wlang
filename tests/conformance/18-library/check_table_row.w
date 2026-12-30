// rules: std.macro.table macro.fail.report
// kind: compile-error
// flags: --lib
// A row of check.table that is not a literal .{…} fails at the row.
check :: import "std/check"
pair :: fn(a: int, b: int) {}
test "t" {
    @check.table(pair, .{ 1, 2 }, 3)
}
