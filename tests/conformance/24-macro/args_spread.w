// rules: macro.call.args
// kind: compile-error
// A spread argument is not permitted.
m :: fn(a: ..code) -> code { return #quote(0) }
main :: fn(sys: *System) -> int {
    xs := [2]int.{ 1, 2 }
    return @m(..xs[..])
}
