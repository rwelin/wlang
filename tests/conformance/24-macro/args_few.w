// rules: macro.call.args
// kind: compile-error
// Too few arguments.
m :: fn(a: code, b: code) -> code { return a }
main :: fn(sys: *System) -> int {
    return @m(1)
}
