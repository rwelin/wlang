// rules: decl.order.cycle
// kind: compile-error
// flags: --lib
B :: C + 1
A :: B
C :: A
