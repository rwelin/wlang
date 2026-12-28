// rules: expr.untyped.binary
// kind: compile-error
// flags: --lib
// 200 + 100 is evaluated in u8 and overflows, even though the whole is 250
x : u8 : 200 + 100 - 50
