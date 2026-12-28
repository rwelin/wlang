// rules: type.struct.recursive
// kind: compile-error
// flags: --lib
A :: struct { b: B }
B :: struct { a: [2]A }
