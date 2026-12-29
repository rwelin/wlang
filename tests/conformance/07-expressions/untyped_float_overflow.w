// rules: expr.untyped.float_value expr.untyped.fit
// kind: compile-error
// flags: --lib
// a FLOAT literal that rounds to an infinity does not fit
A : f32 : 1e39
B :: 1e309
C : f32 : -(3.4028235677973367e38)
D : f32 : 3.4028235677973366e38
E :: 2.0 * 1.7976931348623158e308
