// E0907: a lookup that waits for an expansion that needs the declaration.
derive :: import "std/derive"

Q :: struct { a: Nope }
@derive.eq(Q, q_eq)

main :: fn(sys: *System) -> int { return 0 }
