// rules: type.poison.def mem.static.poison trap.msg.table
// kind: trap
Oops :: error "oops"
Thing :: struct { n: int }
make :: fn() -> (*Thing, Error) { return _, Oops }
main :: fn(sys: *System) -> int {
    t, err := make()
    // the error is ignored: t is the poison pointer
    _ = err
    return t.n
}
