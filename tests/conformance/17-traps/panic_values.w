// rules: trap.format.values builtin.panic.format
// kind: trap
P :: struct { x: int; label: string }
main :: fn(sys: *System) -> int {
    o: ?P = P.{ x = 3, label = "three" }
    none_p: ?P = none
    panic("got % and %", o, none_p)
}
