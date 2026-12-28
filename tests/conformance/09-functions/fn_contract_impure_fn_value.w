// rules: fn.contract.pure
// kind: compile-error
// flags: --lib
g :: fn(f: fn() -> bool) requires f() {}
