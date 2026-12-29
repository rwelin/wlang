// rules: expr.conv.table
// kind: run
// The extreme values that truncate into range: -2^63 itself, and values just
// above the minimum minus one for narrower types.
fmt :: import "std/fmt"
main :: fn(sys: *System) -> int {
    a := -9223372036854775808.0
    b := -2147483648.5
    c := -128.9
    d := 255.9
    e: f32 = -32768.75
    _ = fmt.print(sys.stdout, "% % % % %\n", cast(i64, a), cast(i32, b), cast(i8, c), cast(u8, d), cast(i16, e))
    return 0
}
