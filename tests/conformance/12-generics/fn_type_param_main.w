// rules: generic.param.type_needs_dollar ct.only.runtime
// kind: compile-error
size :: fn(t: type) -> int { return size_of(t) }
main :: fn(sys: *System) -> int { return size(int) - 8 }
