// rules: ct.only.runtime
// kind: compile-error
fields :: fn(t: type) -> int { return unwrap(type_info(t).record) }
S :: struct { a: int; b: int }
main :: fn(sys: *System) -> int { return fields(S) - 2 }
