// rules: macro.splice.check macro.loc.rule
// kind: compile-error
// Spliced code is checked in place; a binary operator of the quote is
// located at its first token, here the argument (direct).
bad :: fn(e: code) -> code { return #quote($(e) + "text") }
main :: fn(sys: *System) -> int {
    x := 1
    return @bad(x)
}
