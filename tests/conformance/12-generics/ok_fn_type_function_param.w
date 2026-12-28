// rules: generic.typefn.result conf.impl.accept
// kind: check
// flags: --lib
Pair :: fn($T: type) -> type { return struct { a: T; b: T } }
f :: fn(p: Pair(int)) {}
