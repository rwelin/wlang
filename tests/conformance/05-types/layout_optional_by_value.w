// rules: type.struct.recursive
// kind: compile-error
// flags: --lib
S :: struct { o: ?S }
