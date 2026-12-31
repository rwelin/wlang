// rules: generic.dollar.where
// kind: compile-error
// flags: --lib
// A `$` in a result type is a pattern (generic.infer.expected); elsewhere
// in a body it is an error.
f :: fn(x: int) -> $T {
    y: $U = x
    return y
}
g :: fn() -> int { return f(1) }
