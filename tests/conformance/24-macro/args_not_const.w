// rules: macro.call.args
// kind: compile-error
// A non-code argument must be comptime-known.
m :: fn(n: int, e: code) -> code { return e }
main :: fn(sys: *System) -> int {
    k := 2
    return @m(k, 1)
}
