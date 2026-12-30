// rules: macro.splice.check macro.loc.direct
// kind: compile-error
// An error in argument syntax is located in the argument.
id :: fn(e: code) -> code { return #quote(0 + $(e)) }
main :: fn(sys: *System) -> int {
    return @id(1 +
        undefined_name)
}
