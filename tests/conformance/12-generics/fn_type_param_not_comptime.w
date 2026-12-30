// rules: generic.param.type_needs_dollar ct.only.fn
// kind: run
// A parameter of type `type` need not be a $ parameter: it makes the
// function compile-time-only (§13.9).
size :: fn(t: type) -> int { return size_of(t) }
N :: size([3]u16)
main :: fn(sys: *System) -> int { return N - 6 }
