// rules: ct.trap.dep ct.trap.stmt
// kind: run
// A dependent trap in a for header over a string.
k :: fn($T: type, deep: bool) -> int {
    s := 0
    if deep {
        for f in field_info(T, 0).name { s += 1 }
    }
    return s
}
main :: fn(sys: *System) -> int { return k(int, false) }
