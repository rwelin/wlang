// rules: macro.call.meaning
// kind: compile-error
// flags: --ct-steps=100000
// The invocation is one compile-time evaluation: the step limit applies,
// E0902 at the invocation.
spin :: fn(e: code) -> code {
    n := 0
    while true { n += 1 }
    return e
}
main :: fn(sys: *System) -> int {
    return @spin(1)
}
