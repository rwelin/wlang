// rules: expr.assignable type.type.mismatch
// kind: compile-error
// flags: --lib
f :: fn() -> int { return int }
