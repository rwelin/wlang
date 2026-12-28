// rules: fn.old.where
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> int { return old(x) }
