// rules: macro.splice.check macro.loc.rule
// kind: compile-error
// An error in code written by a quote is located at the invocation.
bad :: fn() -> code { return #quote(1 + "text") }
main :: fn(sys: *System) -> int {
    return @bad()
}
