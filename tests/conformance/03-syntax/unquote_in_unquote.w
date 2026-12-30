// rules: syn.unquote.where
// kind: compile-error
// flags: --lib
// the operand of an unquote is not inside the quote
g :: fn(c: int) -> int { return c }
q :: fn() { _ = #quote($(g($(1)))) }
