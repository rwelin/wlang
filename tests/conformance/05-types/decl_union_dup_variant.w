// rules: type.union.unique
// kind: compile-error
// flags: --lib
U :: union { a; a: int }
