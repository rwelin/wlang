// rules: code.quote.convert
// kind: compile-error
// flags: --lib
// In a string position only a string or a code is permitted.
q :: fn(c: code) -> code {
    return #quote { test $(1) {} }
}
