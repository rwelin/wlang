// rules: expr.untyped.def expr.untyped.fit
// kind: compile-error
// flags: --lib
// ~ is an operation on its operand: the literal 256 does not fit u8
X : u8 : ~256
