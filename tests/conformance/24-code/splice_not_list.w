// rules: code.quote.splice
// kind: compile-error
// flags: --lib
// A list splice needs a []code or a list code.
q :: fn(c: code) -> code {
    return #quote(f($(..5)))
}
