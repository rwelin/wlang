// rules: syn.unquote.list syn.name.unquote
// kind: compile-error
// flags: --lib
// a list splice is not a Name
q :: fn() { _ = #quote(v.$(..xs)) }
