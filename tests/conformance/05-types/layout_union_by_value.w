// rules: type.struct.recursive
// kind: compile-error
// flags: --lib
U :: union { a: U; b }
