// rules: expr.lit.other diag.code.one conf.impl.reject
// kind: compile-error
// flags: --lib
U :: union { a: int; b }
x :: U.{ a = 1 }
