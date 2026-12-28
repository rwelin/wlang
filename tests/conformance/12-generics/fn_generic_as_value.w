// rules: generic.not_value type.fn.generic_value
// kind: compile-error
// flags: --lib
id :: fn(x: $T) -> T { return x }
f :: fn() { g := id }
