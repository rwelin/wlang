// rules: ct.must.exec ct.trap.fail
// kind: compile-error
// cmd: run
// An else if with a trap statement as its condition does not make what
// follows the if conditional.
f :: fn($T: type, d: bool) -> int {
    k := 0
    if d { k = 1 } else if field_info(T, 0).offset == 0 { k = 2 }
    return k + field_info(T, 1).offset
}
main :: fn(sys: *System) -> int { return f(int, true) }
