// rules: syn.unquote.where
// kind: compile-error
// flags: --lib
// an unquote outside a quote, as an operand
x :: 1
f :: fn() -> int { return $(x) }
