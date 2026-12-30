// rules: type.bytes.ops
// kind: compile-error
// the bytes behind a bytes value cannot be written
main :: fn(sys: *System) -> int {
    b := cast(bytes, "abc")
    b[0] = 1
    return 0
}
