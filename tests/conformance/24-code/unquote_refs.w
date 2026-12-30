// rules: code.quote.convert
// kind: compile-error
// flags: --lib
// A value that cannot be materialised (it has references) cannot be
// unquoted.
q :: fn(c: code) -> code {
    xs := [2]int.{ 1, 2 }
    return #quote(f($(xs[..])))
}
