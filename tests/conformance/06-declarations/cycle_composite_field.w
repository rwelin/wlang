// rules: decl.order.cycle_uses decl.order.cycle
// kind: compile-error
// flags: --lib
// a cycle through a composite literal and a field selection: the struct's
// fields are needed while it is being defined
S :: struct { a: [len(S.{}.a)]u8 }
