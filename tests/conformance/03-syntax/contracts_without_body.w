// rules: syn.fn.contract_body
// kind: compile-error
// flags: --lib
f :: fn(x: int) requires x > 0
g :: 1
