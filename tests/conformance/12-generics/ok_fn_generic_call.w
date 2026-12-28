// rules: generic.param.inferred conf.impl.accept
// kind: check
// flags: --lib
id :: fn(x: $T) -> T { return x }
f :: fn() -> int { return id(3) }
