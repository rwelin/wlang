// rules: type.poison.def trap.msg.table
// kind: trap
Oops :: error "oops"
pick :: fn() -> (fn(x: int) -> int, Error) { return _, Oops }
main :: fn(sys: *System) -> int {
    f, err := pick()
    _ = err
    return f(1)
}
