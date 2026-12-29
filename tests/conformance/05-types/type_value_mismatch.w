// rules: type.type.mismatch expr.assignable
// kind: compile-error
// flags: --lib
// a type value where another type is required is E0450, not E0485
f :: fn(x: int) -> int { return x }
g :: fn() -> int { return f(bool) }
h :: fn() {
    x : int = f64
}
