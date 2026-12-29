// rules: decl.order.cycle_uses decl.order.cycle
// kind: compile-error
// flags: --lib
// a cycle through size_of and align_of: E0309 at the first declaration
A :: struct { b: [size_of(B)]u8 }
B :: struct { a: [align_of(A)]u8 }
