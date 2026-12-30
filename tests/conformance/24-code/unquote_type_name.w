// rules: code.quote.convert
// kind: compile-error
// flags: --lib
// A type cannot be unquoted in a name position.
q :: fn(c: code) -> code {
    return #quote(p.$(int))
}
