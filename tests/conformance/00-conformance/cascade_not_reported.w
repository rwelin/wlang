// rules: diag.report.cascade
// kind: compile-error
// flags: --lib
A :: B + 1
B :: undefined_name
C :: A * 2
f :: fn() -> int { return C }
