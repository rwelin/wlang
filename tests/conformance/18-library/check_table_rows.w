// rules: std.macro.table macro.fail.report
// kind: compile-error
// flags: --lib
// A typed row and a row with element names are not rows.
check :: import "std/check"
P :: struct { a: int; b: int }
pair :: fn(a: int, b: int) {}
test "typed" {
    @check.table(pair, .{ 1, 2 }, P.{ 2, 2 })
}
test "named" {
    @check.table(pair, .{ a = 1, b = 1 })
}
