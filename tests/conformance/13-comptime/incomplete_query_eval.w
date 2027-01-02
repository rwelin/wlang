// rules: ct.typeinfo.known ct.typeinfo.complete
// kind: compile-error
// A query of an incomplete type in an instantiation that an evaluation
// needs is reported at the query (E0907).
count :: fn($t: type) -> int { return unwrap(type_info(t).record) }
S :: struct { a: int; b: [count(S)]int }
main :: fn(sys: *System) -> int { return 0 }
