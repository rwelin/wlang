// rules: decl.order.cycle
// kind: compile-error
// flags: --lib
S :: struct { a: [size_of(S)]u8 }
