// rules: generic.infer.unbound fn.variadic.infer
// kind: compile-error
// flags: --lib
first :: fn(xs: ..$T) -> int { return len(xs) }
f :: fn() -> int { return first() }
