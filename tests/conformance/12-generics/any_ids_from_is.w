// rules: generic.any.ids generic.any.from
// kind: run
// a type that reaches only any_is or from_any gets a type id too, so it
// takes a place in the numbering (main.B < main.Ba < main.Bf < main.C)
fmt :: import "std/fmt"
B :: struct { y: int }
Ba :: struct { y: int }
Bf :: struct { y: int }
C :: struct { z: int }
main :: fn(sys: *System) -> int {
    b := B.{y = 7}
    a := to_any(&b)
    if any_is(a, Ba) {
        _ = from_any(Bf, a)
    }
    _ = fmt.print(sys.stdout, "%\n", type_id(C) - type_id(B))
    return 0
}
