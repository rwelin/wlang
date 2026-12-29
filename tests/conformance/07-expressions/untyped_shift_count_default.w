// rules: expr.expected.shift type.int.shift
// kind: trap
// an untyped count takes int, not the left operand's type: 300 is valid
// and the shift traps at run time
main :: fn(sys: *System) -> int {
    m : u8 = 1
    x := m << 300
    return cast(int, x)
}
