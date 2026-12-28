// rules: type.opt.ops conf.impl.accept
// kind: check
// flags: --lib
f :: fn(x: ?int) -> int { return unwrap(x) }
