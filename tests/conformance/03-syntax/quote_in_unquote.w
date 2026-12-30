// rules: syn.quote.nest syn.unquote.where
// kind: check
// flags: --lib
// a quote in the operand of an unquote is not nested in the outer quote
// (the operand is not part of it): the program parses and is valid
g :: fn(c: code) -> int { return 1 }
q :: fn(c: code) -> code { return #quote($(g(#quote(1)))) }
