// rules: syn.unquote.list
// kind: compile-error
// flags: --lib
// the operand of a spread is not a list item
f :: fn(xs: ..int) {}
q :: fn() { _ = #quote(f(..$(..xs))) }
