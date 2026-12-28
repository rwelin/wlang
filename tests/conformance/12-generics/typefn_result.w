// rules: generic.typefn.result
// kind: compile-error
// flags: --lib
Pair :: fn($T: type) -> (type, int) { return struct { a: T }, 1 }
X :: Pair(int)
