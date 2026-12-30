// rules: macro.splice.nested limit.macro.depth
// kind: compile-error
// An expansion that always contains another invocation exceeds the
// nesting limit.
again :: fn(e: code) -> code { return #quote(1 + @again($(e))) }
main :: fn(sys: *System) -> int {
    return @again(0)
}
