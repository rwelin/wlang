// rules: expr.lit.other
// kind: compile-error
// flags: --lib
U :: union { a: int; b }
x :: U.{ a = 1 }
