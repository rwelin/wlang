// rules: generic.arg.comptime
// kind: compile-error
// flags: --lib
f :: fn($n: int) -> int { return n }
g :: fn(k: int) -> int { return f(k) }
