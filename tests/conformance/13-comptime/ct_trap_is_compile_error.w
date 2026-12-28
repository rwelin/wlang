// rules: ct.trap.error
// kind: compile-error
// flags: --lib
f :: fn(x: int) -> int { return 10 / x }
X :: f(0)
