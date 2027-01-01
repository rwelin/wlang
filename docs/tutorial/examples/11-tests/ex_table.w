check :: import "std/check"
str   :: import "std/str"

expect :: fn(s: string, want: int) {
    n, err := str.parse_int(s, 10)
    @check.eq(err, ok)
    @check.eq(n, want)
}

expect_error :: fn(s: string, offset: int) {
    _, err, d := str.parse_int(s, 10)
    @check.ne(err, ok)
    @check.eq(d.offset, offset)
}

test "numbers" {
    @check.table(expect,
        .{ "0", 0 },
        .{ "42", 42 },
        .{ "-17", -17 },
        .{ "9223372036854775807", 9223372036854775807 })
}

test "not numbers" {
    @check.table(expect_error,
        .{ "4x", 1 },
        .{ "--1", 1 },
        .{ "12 ", 2 })
}
