// rules: type.enum.closed trap.msg.table
// kind: trap
Color :: enum { red; green; blue }
main :: fn(sys: *System) -> int {
    n := 3
    c := cast(Color, n)
    return cast(int, c)
}
