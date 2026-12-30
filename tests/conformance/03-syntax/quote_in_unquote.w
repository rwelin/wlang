// rules: syn.quote.nest syn.unquote.where v0.later.report
// kind: compile-error
// flags: --lib
// a quote in the operand of an unquote is not nested in the outer quote
// (the operand is not part of it): the program parses
g :: fn(c: int) -> int { return c }
q :: fn() { _ = #quote($(g(#quote(1)))) }
