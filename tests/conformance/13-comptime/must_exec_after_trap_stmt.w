// rules: ct.must.exec ct.trap.fail ct.trap.stmt
// kind: compile-error
// cmd: run
// A trap statement inside a conditional branch does not cancel the error
// of a later unguarded site.
f :: fn($T: type, deep: bool) -> int {
    x := 0
    if deep { x = field_info(T, 1).offset }
    return x + field_info(T, 0).offset
}
main :: fn(sys: *System) -> int { return f(int, false) }
