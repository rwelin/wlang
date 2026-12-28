// rules: fn.variadic.any
// kind: compile-error
// flags: --lib
count :: fn(args: ..any) -> int { return len(args) }
f :: fn() -> int { return count(int) }
