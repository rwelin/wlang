// rules: ct.trap.dep ct.trap.stmt
// kind: run
// A trap statement that declares a binding used in its body: the body is
// not checked (the statement traps before it).
f :: fn($T: type, deep: bool) -> int {
    s := 0
    if deep {
        for i in 0..field_info(T, 0).offset { s += i }
    }
    return s
}
main :: fn(sys: *System) -> int { return f(int, false) }
