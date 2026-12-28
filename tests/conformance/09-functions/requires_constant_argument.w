// rules: fn.requires.const_args
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> int requires x > 0 { return x }
g :: fn() -> int { return f(0) }
