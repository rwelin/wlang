// rules: ct.where.positions conf.impl.accept
// kind: check
// flags: --lib
f :: fn() -> int { return 1 }
N :: #run f()
