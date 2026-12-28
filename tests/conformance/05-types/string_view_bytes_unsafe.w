// rules: type.string.construct expr.call.unsafe
// kind: compile-error
// flags: --lib
str :: import "std/str"
f :: fn(b: []u8) -> string {
    s, _ := str.view_bytes(b)
    return s
}
