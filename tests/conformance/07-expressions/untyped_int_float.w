// rules: expr.untyped.int expr.untyped.fit
// kind: compile-error
// flags: --lib
// an INT may take a float type if exactly representable
A : f64 : 9007199254740992
B : f32 : 16777217
