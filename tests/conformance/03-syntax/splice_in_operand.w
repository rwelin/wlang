// rules: syn.unquote.list
// kind: compile-error
// flags: --lib
// a list splice is an item of a list, not an operand
f :: fn(x: int) -> int { return x }
q :: fn() { _ = #quote(f($(..xs) + 1)) }
