// rules: ct.only.body type.expr.position
// kind: compile-error
// flags: --lib
// A type value that is not comptime-known cannot be used as a type.
zero :: fn(t: type) -> int {
    x: t
    return 0
}
