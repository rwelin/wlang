// rules: ct.must.exec ct.trap.fail
// kind: compile-error
// cmd: run
// The unguarded case.
f :: fn($T: type, deep: bool) -> int {
    x := 0
    return x + field_info(T, 0).offset
}
main :: fn(sys: *System) -> int { return f(int, false) }
