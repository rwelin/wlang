// rules: ct.trap.dep ct.trap.stmt stmt.if.unwrap
// kind: run
// Dependent traps in if bindings and local variables under a run-time
// condition.
f :: fn($T: type, deep: bool) -> int {
    if deep {
        if n := type_info(T).record {
            return n + field_info(T, 0).offset
        }
    }
    return 0
}
E :: enum { a; b }
g :: fn($T: type, deep: bool) -> int {
    if deep {
        if v := nonzero(member_info(T, 0).pattern) {
            return cast(int, v)
        }
    }
    return 0
}
nonzero :: fn(x: u64) -> ?u64 {
    if x == 0 { return none }
    return x
}
h :: fn($T: type, deep: bool) -> int {
    if deep {
        x := field_info(T, 0).offset
        return x
    }
    return 0
}
main :: fn(sys: *System) -> int { return f(int, false) + g(int, false) + g(E, false) + h(int, false) }
