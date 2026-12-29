// rules: expr.untyped.neg_op expr.untyped.fit expr.op.undefined
// kind: compile-error
// flags: --lib
// a sign is part of the literal; a '-' on anything else is an operation
A : u8 : -(-(1))
B : i8 : -(-(-128))
C : u8 : -(1 + 2)
D : i8 : -(-128 + 0)
E : u8 : -~0
