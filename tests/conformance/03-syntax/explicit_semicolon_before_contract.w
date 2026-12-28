// rules: syn.grammar.full
// kind: compile-error
// flags: --lib
f :: fn(x: int); requires x > 0 {}
