// rules: ct.only.runtime
// kind: compile-error
// main cannot call a compile-time-only function outside a compile-time
// position, nor use one as a value.
fields :: fn(t: type) -> int { return unwrap(type_info(t).record) }
S :: struct { a: int; b: int }
main :: fn(sys: *System) -> int {
    n := #run fields(S)          // a compile-time position
    f := fields
    return fields(S) - n
}
