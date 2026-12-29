// rules: expr.call.order ct.foreign
// kind: compile-error
// flags: --lib
// E0904 is checked before the arguments and before E0701
labs :: #foreign "labs" unsafe fn(x: i64) -> i64
N :: labs(nope)
