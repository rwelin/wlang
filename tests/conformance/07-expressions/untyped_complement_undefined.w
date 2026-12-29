// rules: expr.untyped.def expr.op.undefined
// kind: compile-error
// flags: --lib
// ~ on an untyped FLOAT (f64) or CHAR (rune) is E0446 at the operator
X :: ~1.0
Y :: ~'a'
