// rules: macro.insert.operand
// kind: compile-error
// The operand of #insert must be code.
main :: fn(sys: *System) -> int {
    #insert "x := 1"
    return 0
}
