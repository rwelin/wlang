// rules: ct.trap.dep ct.trap.stmt stmt.define.multi
// kind: run
// Dependent traps in := statements with one and two names.
f :: fn($T: type, deep: bool) -> int {
    s := 0
    if deep {
        x := 1 + field_info(T, 0).offset; s = x
    }
    return s
}
g :: fn($T: type, deep: bool) -> int {
    s := 0
    if deep {
        a, b := 2, field_info(T, 0).offset
    }
    return s
}
main :: fn(sys: *System) -> int { return f(int, false) + g(int, false) }
