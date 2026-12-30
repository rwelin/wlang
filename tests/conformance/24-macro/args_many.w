// rules: macro.call.args
// kind: compile-error
// Too many arguments.
m :: fn(a: code) -> code { return a }
main :: fn(sys: *System) -> int {
    return @m(1, 2)
}
