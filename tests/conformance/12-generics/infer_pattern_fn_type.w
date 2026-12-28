// rules: generic.infer.pattern type.fn.no_dollar
// kind: compile-error
// flags: --lib
apply :: fn(f: fn(x: int) -> $T, x: int) -> T { return f(x) }
