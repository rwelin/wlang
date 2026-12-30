// rules: syn.quote.nest
// kind: compile-error
// flags: --lib
// quotes do not nest
q :: fn() { _ = #quote(#quote(a) + 1) }
