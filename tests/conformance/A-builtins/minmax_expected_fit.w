// rules: builtin.minmax.expected expr.untyped.fit
// kind: compile-error
// The arguments take the expected type u8, in which 300 does not fit.
main :: fn(sys: *System) -> int {
    x : u8 = min(4, 300)
    return cast(int, x)
}
