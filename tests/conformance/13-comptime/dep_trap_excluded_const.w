// rules: ct.trap.dep ct.trap.stmt ct.must.exec
// kind: run
// A trapping excluded operand in a local constant's value, under a run-time
// condition: the constant is a trap statement, not an error.
f :: fn($T: type, $B: bool, deep: bool) -> int {
    if deep {
        K :: B && field_info(T, 0).offset > 0
        if K { return 1 }
    }
    return 0
}
main :: fn(sys: *System) -> int { return f(int, false, false) + f(int, true, false) }
