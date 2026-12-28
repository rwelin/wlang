// rules: decl.order.cycle
// kind: compile-error
// flags: --lib
A :: B * 2
B :: A + 1
