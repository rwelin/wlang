// rules: expr.conv.bytes
// kind: compile-error
// there is no cast from bytes to string
main :: fn(sys: *System) -> int {
    s := cast(string, cast(bytes, "abc"))
    return len(s)
}
