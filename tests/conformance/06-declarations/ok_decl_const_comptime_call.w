// rules: decl.const.comptime ct.where.any_fn conf.impl.accept
// kind: check
// flags: --lib
f :: fn() -> int { return 1 }
X :: f()
