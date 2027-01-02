// rules: ct.must.exec ct.trap.fail stmt.defer.scope
// kind: compile-error
// cmd: run
// A trap statement in a deferred statement does not make what follows the
// defer conditional: the must-execute query after it is an error.
f :: fn($T: type, a: []int) -> int {
    defer a[0] = field_info(T, 0).offset
    return field_info(T, 1).offset
}
main :: fn(sys: *System) -> int { b := [1]int.{ 0 }; return f(int, b[..]) }
