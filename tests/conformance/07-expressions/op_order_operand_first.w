// rules: expr.op.order diag.report.per_unit
// kind: compile-error
// flags: --lib
// an operator is checked after its operands: when both the operand and the
// operator are in error, the operand's error comes first in each unit
neg_overflow :: fn() { x : u8 = -(255 + 1) }
neg_inner :: fn() { x : u8 = - -(1 + 0) }
neg_fold :: fn() { x : i8 = -(-128 - 1) }
compl_overflow :: fn() { x : u8 = ~(255 + 1) }
shift_left :: fn() { x : u8 = (255 + 1) << 300 }
div_left :: fn() { x : u8 = (200 + 100) / 0 }
neg_cast :: fn() { x := -(cast(u8, 300)) }
mismatch_left :: fn() { x := (cast(u8, 255) + 1) - "a" }
