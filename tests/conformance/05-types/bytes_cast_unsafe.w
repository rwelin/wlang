// rules: expr.conv.bytes
// kind: compile-error
// a cast between []u8 and bytes is unsafe: E0702
main :: fn(sys: *System) -> int {
    a: [2]u8
    b := cast(bytes, a[..])
    return len(b)
}
