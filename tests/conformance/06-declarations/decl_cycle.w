// rules: decl.order.cycle
// kind: compile-error
// flags: --lib
A :: B + 1
B :: C + 1
C :: A + 1
