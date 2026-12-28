// rules: expr.assignable
// kind: compile-error
// flags: --lib
f : fn(x: int) -> int : fn(x: int) -> bool { return true }
