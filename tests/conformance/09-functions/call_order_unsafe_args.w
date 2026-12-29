// rules: expr.call.order expr.call.unsafe
// kind: compile-error
// flags: --lib
// E0701 is checked before the arguments
labs :: #foreign "labs" unsafe fn(x: i64) -> i64
f :: fn() -> i64 { return labs(nope) }
