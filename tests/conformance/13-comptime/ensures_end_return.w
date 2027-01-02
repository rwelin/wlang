// rules: ct.must.exec fn.ensures.eval ct.trap.fail
// kind: compile-error
// cmd: run
// The end of a body without results returns: reached, it makes the
// ensures clause must execute.
f :: fn($T: type, a: []int)
    ensures a[0] == field_info(T, 0).offset
{
    a[0] = 1
}
main :: fn(sys: *System) -> int { b := [1]int.{ 0 }; f(int, b[..]); return 0 }
