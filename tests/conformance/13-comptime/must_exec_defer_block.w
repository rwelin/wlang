// rules: ct.must.exec ct.trap.fail stmt.defer.scope
// kind: compile-error
// cmd: run
// The same with a deferred block.
f :: fn($T: type, a: []int) -> int {
    defer { a[0] = field_info(T, 0).offset }
    return field_info(T, 1).offset
}
main :: fn(sys: *System) -> int { b := [1]int.{ 0 }; return f(int, b[..]) }
