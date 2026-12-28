// rules: fn.contract.pure
// kind: compile-error
// flags: --lib
f :: fn(x: int) { assert(x > 0, "%", panic("no")) }
