// rules: ct.trap.dep ct.trap.stmt
// kind: run
// A dependent trap in a while condition under a run-time condition.
f :: fn($T: type, deep: bool) -> int {
    s := 0
    if deep {
        while s < field_info(T, 0).offset { s += 1 }
    }
    return s
}
main :: fn(sys: *System) -> int { return f(int, false) }
