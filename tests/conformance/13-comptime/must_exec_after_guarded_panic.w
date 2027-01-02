// rules: ct.must.exec ct.trap.fail
// kind: compile-error
// cmd: run
// A terminating statement inside a conditional branch does not stop later
// sites of the enclosing block from executing: the failing query is an
// error.
f :: fn($T: type, bad: bool) -> int {
    if bad { panic("bad") }
    return field_info(T, 0).offset
}
main :: fn(sys: *System) -> int { return f(int, false) }
