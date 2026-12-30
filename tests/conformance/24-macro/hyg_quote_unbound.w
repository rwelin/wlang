// rules: macro.hyg.resolve
// kind: compile-error
// A quote-context name does not see the invocation's locals.
get :: fn() -> code { return #quote(secret) }
main :: fn(sys: *System) -> int {
    secret := 1
    return @get()
}
