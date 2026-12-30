// rules: macro.splice.category
// kind: compile-error
// A list does not suit an operand position.
two :: fn() -> code { return #quote { a(); b() } }
main :: fn(sys: *System) -> int {
    x := @two()
    return 0
}
