// rules: v0.later.report
// kind: compile-error
// flags: --lib
// The expression form of #quote; its contents are syntax only.
Q :: #quote(a + f(b))
