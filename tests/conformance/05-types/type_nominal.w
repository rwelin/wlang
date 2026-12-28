// rules: type.identity.nominal expr.assignable
// kind: compile-error
// flags: --lib
A :: struct { x: int }
B :: struct { x: int }
f :: fn(a: A) -> B { return a }
