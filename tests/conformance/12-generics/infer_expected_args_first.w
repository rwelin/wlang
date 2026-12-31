// rules: generic.infer.expected expr.assignable
// kind: compile-error
// flags: --lib
id :: fn(x: $T) -> $T { return x }
f :: fn() -> u8 {
    x: u8 = id(3)
    return x
}
