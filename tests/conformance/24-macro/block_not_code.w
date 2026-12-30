// rules: macro.call.block
// kind: compile-error
// The parameter for a trailing block must have type code or ..code.
m :: fn(e: code, n: int) -> code { return e }
main :: fn(sys: *System) -> int {
    @m(1) { f() }
    return 0
}
