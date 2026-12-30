// rules: macro.call.meaning macro.fail.report
// kind: compile-error
// A macro's requires violation is a compile-time trap at the invocation.
small :: fn(n: int, e: code) -> code
    requires n < 10
{
    return e
}
main :: fn(sys: *System) -> int {
    return @small(20, 1)
}
