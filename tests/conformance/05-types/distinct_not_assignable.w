// rules: type.distinct.new expr.assignable
// kind: compile-error
// flags: --lib
Id :: distinct u32
f :: fn(x: u32) -> Id { return x }
