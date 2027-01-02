// rules: ct.typeinfo.known ct.typeinfo.complete
// kind: run
// A query in an evaluation of another, complete type's definition.
count :: fn($t: type) -> int { return unwrap(type_info(t).record) }
A :: struct { x: [count(B)]int }
B :: struct { y: int; z: int }
main :: fn(sys: *System) -> int { a: A; return len(a.x) - 2 }
