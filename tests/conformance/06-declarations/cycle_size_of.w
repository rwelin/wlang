// rules: decl.order.cycle_uses decl.order.cycle
// kind: compile-error
// flags: --lib
// a type whose definition needs its own size through size_of
S :: struct { a: [size_of(S)]u8 }
