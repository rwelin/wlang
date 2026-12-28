// rules: generic.infer.later expr.untyped.fit
// kind: compile-error
// flags: --lib
add :: fn(a: $T, b: T) -> T { return a + b }
f :: fn(x: u8) -> u8 { return add(x, 300) }
