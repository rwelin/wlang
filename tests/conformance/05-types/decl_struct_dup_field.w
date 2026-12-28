// rules: type.struct.unique
// kind: compile-error
// flags: --lib
S :: struct { a: int; a: u8 }
