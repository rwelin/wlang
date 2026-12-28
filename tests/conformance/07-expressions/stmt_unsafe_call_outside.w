// rules: expr.call.unsafe mem.unsafe.context
// kind: compile-error
// flags: --lib
g :: unsafe fn() {}
f :: fn() { g() }
