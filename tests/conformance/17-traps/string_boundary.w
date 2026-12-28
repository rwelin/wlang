// rules: type.string.slice trap.msg.table
// kind: trap
main :: fn(sys: *System) -> int {
    s := "añb"
    i := 2
    t := s[..i]
    return len(t)
}
