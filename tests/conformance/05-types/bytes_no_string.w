// rules: type.bytes.form expr.conv.bytes
// kind: compile-error
// bytes and string are different types: a string is not a bytes, and
// there is no cast from bytes to string (it would need validation)
main :: fn(sys: *System) -> int {
    b: bytes = "abc"
    return len(b)
}
