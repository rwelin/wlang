// rules: type.int.shift conf.impl.accept
// kind: check
// flags: --lib
f :: fn(a: u8, b: int) -> u8 { return a << b }
