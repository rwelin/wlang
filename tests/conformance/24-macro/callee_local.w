// rules: macro.call.callee
// kind: compile-error
// A local constant is not a macro, even if its value is a function.
id :: fn(e: code) -> code { return e }
f :: fn() -> int {
    m :: fn(e: code) -> code { return e }
    return @m(0)
}
g :: fn() -> int {
    a :: id
    return @a(1)
}
main :: fn(sys: *System) -> int { return 0 }
